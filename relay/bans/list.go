package bans

import (
	"bytes"
	"fmt"
	"net/netip"
	"slices"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

// List is a ban list as a file of its lines gives it: every entry Parse could read, and for each value the entry in
// force, the latest. It doesn't change once made, so several goroutines may read it at once.
type List struct {
	entries  []Entry         // every entry read, in the file's order
	latest   map[valueOf]int // for each subject's value, the index in entries of its latest entry
	lengths  []prefixLength  // every prefix length a network has, once each, the longest first
	problems []Problem       // the lines left out, and those that don't follow the line before them
	head     string          // the hash the next line follows: the last line's, or genesis
	torn     int             // the bytes of a torn last line, left out
}

// prefixLength is a network's length, in bits, and which family it is of.
type prefixLength struct {
	isIPv4 bool
	bits   int
}

// valueOf is one value of one subject.
type valueOf struct {
	subject Subject
	value   string
}

// Fault is what's wrong with a line of a ban file.
type Fault string

const (
	// Unreadable is a line that isn't an entry: not JSON, not this format's version, a key in another case or given
	// twice, a field missing, a value its rule refuses, or no hash at its end. Parse leaves it out.
	Unreadable Fault = "a line that isn't an entry"
	// Edited is a line its hash doesn't cover: changed after it was written. Parse leaves it out, since what it
	// says can't be trusted.
	Edited Fault = "a line its hash doesn't cover"
	// Unlinked is a line that doesn't follow the line before it: a line before it was removed, moved or added, or
	// the line itself was. Its own hash covers it, so Parse keeps it.
	Unlinked Fault = "a line that doesn't follow the line before it"
)

// Problem is one line of a ban file that breaks the format or its chain: its number, counting the file's lines from
// 1, and what's wrong with it. It never holds the line's text.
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

// Parse reads a ban file: JSON lines, each ended by a newline, chained by their hashes, as the package's
// documentation gives them. A line it can't read, or that its hash doesn't cover, is left out; a line that doesn't
// follow the line before it is kept. Problems lists each, so one bad line never loses the rest, and an edit by hand
// shows up where it is, but for lines removed from the file's start or end, which the file alone can't show (see the
// package's documentation). The first line may follow any hash: 64 zeros for a new list, or a compacted list's last. An
// empty line is nothing, neither an entry nor a problem, and the line after it must follow the line before it.
//
// A last line with no newline is read as a line when it ends with its hash: a whole line, which only its newline is
// missing from, as an editor may save it. When it's the start of a line, it's torn: a writer is still writing it, or
// was stopped in the middle, so it's left out, isn't a problem, and Torn gives its length. Anything else is a problem,
// so another file, of one line with no newline, isn't taken for an empty list. Parse(nil) is the empty list, which a
// new file starts from, as does a file of an empty line.
func Parse(data []byte) *List {
	l := &List{latest: map[valueOf]int{}, head: genesis}
	follows := "" // the hash the next line must follow; "" for any, as the first may
	for number := 1; len(data) > 0; number++ {
		text, rest, whole := bytes.Cut(data, []byte("\n"))
		data = rest
		if len(text) == 0 {
			continue
		}
		if !whole && isTorn(text) {
			l.torn = len(text)
			break
		}
		e, prev, hash, fault := decodeLine(text)
		if fault == "" && follows != "" && prev != follows {
			fault = Unlinked
		}
		if fault != "" {
			l.problems = append(l.problems, Problem{Line: number, Fault: fault})
		}
		if fault == "" || fault == Unlinked {
			l.add(e)
		}
		if follows = hash; hash != "" {
			l.head = hash
		}
	}
	return l
}

// add puts e, which check takes, at the list's end: the latest entry for its value.
func (l *List) add(e Entry) {
	at := valueOf{e.Subject, e.Value}
	if e.Subject == Network {
		network := netip.MustParsePrefix(e.Value)
		if length := (prefixLength{network.Addr().Is4(), network.Bits()}); !slices.Contains(l.lengths, length) {
			l.lengths = append(l.lengths, length)
			slices.SortFunc(l.lengths, func(a, b prefixLength) int { return b.bits - a.bits })
		}
	}
	l.latest[at] = len(l.entries)
	l.entries = append(l.entries, e)
}

// Problems are the lines Parse left out, in the file's order.
func (l *List) Problems() []Problem {
	return slices.Clone(l.problems)
}

// Torn is the length, in bytes, of the torn last line Parse left out: the start of a line, with no newline, that a
// writer is still writing or was stopped in the middle of. It's zero when the file ends with a newline, or with a
// last line that isn't torn. A writer cuts a torn line off before it appends.
func (l *List) Torn() int {
	return l.torn
}

// Entries are every entry Parse read, in the file's order: those in force, and those a later entry or time has
// overtaken.
func (l *List) Entries() []Entry {
	return slices.Clone(l.entries)
}

// Match finds the entry that bans value, of subject, at now: the latest entry for that value, unless it lifts the
// ban or has lapsed. For a network, value is an address, IPv4 or IPv6, and the entry is that of the narrowest network
// that holds it and is banned at now; the lookup costs one map lookup for each prefix length the list's networks
// have, however many networks it holds. For every other subject, value is written as the subject says, and only that
// text matches, at the cost of one map lookup. For a vanished key,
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

// matchNetwork finds the entry in force at now of the narrowest network that holds the address text gives: for each
// prefix length the list's networks have, the longest first, the network of that length that holds the address.
func (l *List) matchNetwork(text string, now time.Time) (Entry, bool) {
	address, err := netip.ParseAddr(text)
	if err != nil {
		return Entry{}, false
	}
	address = address.Unmap()
	for _, length := range l.lengths {
		if length.isIPv4 != address.Is4() {
			continue
		}
		network, err := address.Prefix(length.bits)
		if err != nil {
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

// Append builds the lines that add entries at the file's end, in their order, each ended by a newline and following
// the line before it, the first following the list's last line, for its writer to append; the list doesn't change.
// So a writer appends to the file it last parsed, holding it to itself while it writes. Append refuses an entry a rule
// refuses, naming it by its place among entries and never by its value, and then builds nothing.
func (l *List) Append(entries ...Entry) ([]byte, error) {
	var lines []byte
	prev := l.head
	for index, e := range entries {
		if err := e.check(); err != nil {
			return nil, fmt.Errorf("bans: entry %d: %w", index+1, err)
		}
		text, hash, err := encodeLine(prev, e)
		if err != nil {
			return nil, err
		}
		lines, prev = append(lines, text...), hash
	}
	return lines, nil
}

// Snapshot builds a new file for the list as it is at now: its entries in force, the latest for each value, in the
// file's order, leaving out those a later entry lifted or overtook and those that lapsed. Its first line follows the
// list's last, so the snapshot carries the chain on, and whoever kept the old file's last hash can tell the snapshot
// came from it. Its writer puts it in the old file's place whole (written beside it, then renamed over it), and
// appends after it.
func (l *List) Snapshot(now time.Time) ([]byte, error) {
	var live []Entry
	for index, e := range l.entries {
		if l.latest[valueOf{e.Subject, e.Value}] == index && e.inForce(now) {
			live = append(live, e)
		}
	}
	return l.Append(live...)
}
