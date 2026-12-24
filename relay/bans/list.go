package bans

import (
	"bytes"
	"encoding/json"
	"fmt"
	"net/netip"
	"slices"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// List is a ban list as a file of its lines gives it: every entry Parse could read, and for each value the entry in
// force, the latest. It doesn't change once made, so several goroutines may read it at once.
type List struct {
	entries  []Entry         // every entry read, in the file's order
	latest   map[valueOf]int // for each subject's value, the index in entries of its latest entry
	networks []netip.Prefix  // every network an entry names, once each, in the file's order
	problems []Problem       // the lines left out
}

// valueOf is one value of one subject.
type valueOf struct {
	subject Subject
	value   string
}

// Fault is what's wrong with a line Parse leaves out.
type Fault string

const (
	// Unreadable is a line that isn't an entry: not JSON, not this format's version, a key in another case or given
	// twice, a field missing, or a value its rule refuses.
	Unreadable Fault = "a line that isn't an entry"
)

// Problem is one line of a ban file that Parse leaves out: its number, counting the file's lines from 1, and what's
// wrong with it. It never holds the line's text.
type Problem struct {
	// Line is the line's number, from 1.
	Line int
	// Fault is what's wrong with it.
	Fault Fault
}

// String renders the problem as "line 3: a line that isn't an entry".
func (p Problem) String() string {
	return fmt.Sprintf("line %d: %s", p.Line, p.Fault)
}

// line is one line of a ban file, as JSON. Its keys are written in this order.
type line struct {
	V      int     `json:"v"`
	Type   Subject `json:"type"`
	Value  string  `json:"value"`
	Lift   bool    `json:"lift,omitempty"`
	Why    string  `json:"why"`
	Ticket string  `json:"ticket"`
	At     int64   `json:"at"`
	Until  int64   `json:"until,omitempty"`
}

// version is the format's version, which every line gives as "v".
const version = 1

// Parse reads a ban file: JSON lines, each ended by a newline. A line it can't read is left out, and Problems lists
// it; the others are kept, so one bad line never loses the rest. A last line with no newline is still being written,
// or was cut short, so it's left out too, and isn't a problem. Parse(nil) is the empty list, which a new file starts
// from.
func Parse(data []byte) *List {
	l := &List{latest: map[valueOf]int{}}
	for number := 1; ; number++ {
		text, rest, whole := bytes.Cut(data, []byte("\n"))
		if !whole {
			return l
		}
		data = rest
		e, readable := parseLine(text)
		if !readable {
			l.problems = append(l.problems, Problem{Line: number, Fault: Unreadable})
			continue
		}
		l.add(e)
	}
}

// parseLine reads one line, without its newline, as an entry.
func parseLine(text []byte) (Entry, bool) {
	var w line
	if strict.Decode(text, &w) != nil || w.V != version {
		return Entry{}, false
	}
	e := Entry{Subject: w.Type, Value: w.Value, Lift: w.Lift, Why: w.Why, Ticket: w.Ticket,
		At: time.Unix(w.At, 0).UTC()}
	if w.Until != 0 {
		e.Until = time.Unix(w.Until, 0).UTC()
	}
	return e, e.check() == nil
}

// add puts e, which check takes, at the list's end: the latest entry for its value.
func (l *List) add(e Entry) {
	at := valueOf{e.Subject, e.Value}
	if _, seen := l.latest[at]; !seen && e.Subject == Network {
		l.networks = append(l.networks, netip.MustParsePrefix(e.Value))
	}
	l.latest[at] = len(l.entries)
	l.entries = append(l.entries, e)
}

// Problems are the lines Parse left out, in the file's order.
func (l *List) Problems() []Problem {
	return slices.Clone(l.problems)
}

// Entries are every entry Parse read, in the file's order: those in force, and those a later entry or time has
// overtaken.
func (l *List) Entries() []Entry {
	return slices.Clone(l.entries)
}

// Match finds the entry that bans value, of subject, at now: the latest entry for that value, unless it lifts the
// ban or has lapsed. For a network, value is an address, IPv4 or IPv6, and the entry is that of a network that holds
// it; for every other subject, value is written as the subject says, and only that text matches. For a vanished key,
// it gives the entry whatever an event's date: MatchEvent compares an event's.
func (l *List) Match(subject Subject, value string, now time.Time) (Entry, bool) {
	if subject == Network {
		return l.matchNetwork(value, now)
	}
	return l.inForce(valueOf{subject, value}, now)
}

// inForce is the latest entry for at, when it bans at now.
func (l *List) inForce(at valueOf, now time.Time) (Entry, bool) {
	index, found := l.latest[at]
	if !found || !l.entries[index].inForce(now) {
		return Entry{}, false
	}
	return l.entries[index], true
}

// matchNetwork finds the entry in force at now of the first network, in the file's order, that holds the address
// text gives.
func (l *List) matchNetwork(text string, now time.Time) (Entry, bool) {
	address, err := netip.ParseAddr(text)
	if err != nil {
		return Entry{}, false
	}
	address = address.Unmap()
	for _, network := range l.networks {
		if !network.Contains(address) {
			continue
		}
		if e, banned := l.inForce(valueOf{Network, network.String()}, now); banned {
			return e, true
		}
	}
	return Entry{}, false
}

// MatchEvent finds the entry that bans an event at now: one of its key; of its key's vanishing, when the event is
// dated before the key vanished; of its address, when its kind has one; of the event; or of a hold on it, in that
// order, so a ban comes before a hold.
func (l *List) MatchEvent(ev nostr.Event, now time.Time) (Entry, bool) {
	if e, banned := l.Match(Key, ev.PubKey, now); banned {
		return e, true
	}
	if e, banned := l.Match(Vanished, ev.PubKey, now); banned && ev.CreatedAt < e.At.Unix() {
		return e, true
	}
	if address, addressable := ev.Address(); addressable {
		if e, banned := l.Match(Address, address.String(), now); banned {
			return e, true
		}
	}
	if e, banned := l.Match(Event, ev.ID, now); banned {
		return e, true
	}
	return l.Match(Held, ev.ID, now)
}

// Append builds the lines that add entries at the file's end, in their order, each ended by a newline, for its writer
// to append; the list doesn't change. It refuses an entry a rule refuses, naming it by its place among entries and
// never by its value, and then builds nothing.
func (l *List) Append(entries ...Entry) ([]byte, error) {
	var lines bytes.Buffer
	encoder := json.NewEncoder(&lines)
	encoder.SetEscapeHTML(false)
	for index, e := range entries {
		if err := e.check(); err != nil {
			return nil, fmt.Errorf("bans: entry %d: %w", index+1, err)
		}
		w := line{V: version, Type: e.Subject, Value: e.Value, Lift: e.Lift, Why: e.Why, Ticket: e.Ticket,
			At: e.At.Unix()}
		if !e.Until.IsZero() {
			w.Until = e.Until.Unix()
		}
		if err := encoder.Encode(w); err != nil {
			return nil, err
		}
	}
	return lines.Bytes(), nil
}
