package bans_test

import (
	"bytes"
	"crypto/sha256"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"regexp"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// newWholeLine is a line whose end holds its hash, as the package's doc writes one, apart from the code: the bytes of
// the line before `,"hash":"`, then those 64 lowercase hex digits, then `"}`, last.
func newWholeLine() *regexp.Regexp {
	return regexp.MustCompile(`(?s)^(.+),"hash":"([0-9a-f]{64})"\}$`)
}

// docLine is a line's fields as encoding/json reads them, by the keys the package's doc gives.
type docLine struct {
	Type   bans.Subject `json:"type"`
	Value  string       `json:"value"`
	Lift   bool         `json:"lift"`
	Why    string       `json:"why"`
	Ticket string       `json:"ticket"`
	At     int64        `json:"at"`
	Until  int64        `json:"until"`
	Prev   string       `json:"prev"`
}

// entry is the entry the line's fields say.
func (l docLine) entry() bans.Entry {
	e := bans.Entry{Subject: l.Type, Value: l.Value, Lift: l.Lift, Why: l.Why, Ticket: l.Ticket,
		At: time.Unix(l.At, 0).UTC()}
	if l.Until != 0 {
		e.Until = time.Unix(l.Until, 0).UTC()
	}
	return e
}

// fileLine is a line of a ban file as the doc reads it: its number from 1, its text, its hash when its end holds one,
// and whether that hash covers it.
type fileLine struct {
	number  int
	text    string
	hash    string
	covered bool
}

// linesByTheDoc splits a ban file into its lines that hold something, as the doc reads them, with the last one apart
// when the file doesn't end with a newline; "" when it does.
func linesByTheDoc(whole *regexp.Regexp, data []byte) (lines []fileLine, unended string) {
	parts := strings.Split(string(data), "\n")
	unended = parts[len(parts)-1]
	for index, text := range parts[:len(parts)-1] {
		if text == "" {
			continue
		}
		line := fileLine{number: index + 1, text: text}
		if match := whole.FindStringSubmatch(text); match != nil {
			sum := sha256.Sum256([]byte(match[1]))
			line.hash, line.covered = match[2], hex.EncodeToString(sum[:]) == match[2]
		}
		lines = append(lines, line)
	}
	return lines, unended
}

// newProblem is how a Problem renders, by its doc: its line's number and its fault, and nothing of the line's text.
func newProblem() *regexp.Regexp {
	return regexp.MustCompile(`^line [1-9][0-9]*: (a line that isn't an entry|a line its hash doesn't cover|` +
		`a line that doesn't follow the line before it)$`)
}

// appended is the entry FuzzParse appends to each file: a key's ban.
func appended() bans.Entry {
	return entry(bans.Key, strings.Repeat("f", 64), "spam.repeat", 0)
}

// FuzzParse reads any bytes as a ban file and holds Parse to the package's doc, apart from the code (checkParse),
// then holds Append and Snapshot to theirs (checkAppend, checkSnapshot). Its seeds hold every file a unit table
// parses.
func FuzzParse(f *testing.F) {
	testkit.CheckSeeds(f, f.Name())
	whole, rendered := newWholeLine(), newProblem()
	f.Fuzz(func(t *testing.T, data []byte) {
		list := bans.Parse(data)
		head := checkParse(t, whole, rendered, data, list)
		checkAppend(t, data, list)
		checkSnapshot(t, list, head)
	})
}

// checkParse holds a list to the doc's reading of the file it was parsed from, and gives the hash the next line
// follows: the last hash a line's end holds, or 64 zeros.
//
//   - Each problem names a line that holds something, once, in the file's order, and renders as newProblem says.
//   - A line kept, with no problem or Unlinked, is one whose hash covers it, and gives the entry encoding/json reads
//     in it, in the file's order; a line whose hash doesn't cover it is reported as one Parse can't read or as
//     edited.
//   - A kept line that doesn't follow the hash at the end of the line before it is reported as Unlinked, but for the
//     first, and only such a line is.
//   - A last line with no newline is torn, of its length, when it's the start of a line as the doc writes one (the
//     start of `{"v":1,"type":"`, or more after it) and its end doesn't hold its hash; and is read as a line when it
//     isn't.
func checkParse(t *testing.T, whole, rendered *regexp.Regexp, data []byte, list *bans.List) string {
	t.Helper()
	lines, unended := linesByTheDoc(whole, data)
	opening := `{"v":1,"type":"`
	isTorn := unended != "" && !whole.MatchString(unended) &&
		strings.HasPrefix(unended+opening[min(len(unended), len(opening)):], opening)
	if want := map[bool]int{true: len(unended)}[isTorn]; list.Torn() != want {
		t.Errorf("a torn last line of %d bytes; the doc reads %q as torn: %v", list.Torn(), unended, isTorn)
	}
	if unended != "" && !isTorn {
		last, _ := linesByTheDoc(whole, []byte(unended+"\n"))
		last[0].number = strings.Count(string(data), "\n") + 1
		lines = append(lines, last[0])
	}
	problems := map[int]bans.Fault{}
	last := 0
	for _, p := range list.Problems() {
		if p.Line <= last || !slices.ContainsFunc(lines, func(l fileLine) bool { return l.number == p.Line }) ||
			!rendered.MatchString(p.String()) {
			t.Errorf("the problem %q, after one at line %d, of a file whose lines are %+v", p, last, lines)
		}
		problems[p.Line], last = p.Fault, p.Line
	}
	entries := list.Entries()
	follows, head := "", strings.Repeat("0", 64)
	for _, line := range lines {
		fault, reported := problems[line.number]
		kept := !reported || fault == bans.Unlinked
		var fields docLine
		readable := json.Unmarshal([]byte(line.text), &fields) == nil
		switch {
		case kept && (!line.covered || !readable || len(entries) == 0):
			t.Errorf("line %d kept, %d entries left: covered by its hash %v, JSON %v", line.number, len(entries),
				line.covered, readable)
		case kept:
			if !sameEntry(entries[0], fields.entry()) {
				t.Errorf("line %d gave %+v; encoding/json reads %+v in it", line.number, entries[0], fields.entry())
			}
			entries = entries[1:]
		case !line.covered && fault != bans.Unreadable && fault != bans.Edited:
			t.Errorf("line %d isn't covered by its hash, and is reported as %q", line.number, fault)
		}
		if linked := follows == "" || fields.Prev == follows; kept && linked == reported {
			t.Errorf("line %d follows the line before it: %v; reported as unlinked: %v", line.number, linked, reported)
		}
		if follows = line.hash; line.hash != "" {
			head = line.hash
		}
	}
	if len(entries) > 0 {
		t.Errorf("%d entries that no line kept gives: %+v", len(entries), entries)
	}
	return head
}

// checkAppend appends a key's ban to the file as a writer does, with a torn last line cut off and an unended one ended
// with a newline, and holds the list read again to Append's doc: the file's problems, as they were, and its entries
// and the new one, with no torn line.
func checkAppend(t *testing.T, data []byte, list *bans.List) {
	t.Helper()
	next, err := list.Append(appended())
	if err != nil {
		t.Fatalf("Append: %v", err)
	}
	base := slices.Clone(data[:len(data)-list.Torn()])
	if len(base) > 0 && base[len(base)-1] != '\n' {
		base = append(base, '\n')
	}
	again := bans.Parse(append(base, next...))
	if !slices.Equal(again.Problems(), list.Problems()) || again.Torn() != 0 ||
		!slices.EqualFunc(again.Entries(), append(list.Entries(), appended()), sameEntry) {
		t.Errorf("appended to, the file reads with %v and a torn line of %d bytes, and %d entries; want %v, none and %d",
			again.Problems(), again.Torn(), len(again.Entries()), list.Problems(), len(list.Entries())+1)
	}
}

// checkSnapshot holds the list's Snapshot to its doc: a file that parses with no problem, whose first line follows
// head, and that holds the entries in force, the latest for each value, in the file's order.
func checkSnapshot(t *testing.T, list *bans.List, head string) {
	t.Helper()
	now := day.Add(time.Hour)
	snapshot, err := list.Snapshot(now)
	if err != nil {
		t.Fatalf("Snapshot: %v", err)
	}
	entries := list.Entries()
	type subjectValue struct {
		subject bans.Subject
		value   string
	}
	latest := map[subjectValue]int{}
	for index, e := range entries {
		latest[subjectValue{e.Subject, e.Value}] = index
	}
	var want []bans.Entry
	for index, e := range entries {
		if latest[subjectValue{e.Subject, e.Value}] == index && !e.Lift && (e.Until.IsZero() || now.Before(e.Until)) {
			want = append(want, e)
		}
	}
	compacted := bans.Parse(snapshot)
	if len(compacted.Problems()) != 0 || compacted.Torn() != 0 ||
		!slices.EqualFunc(compacted.Entries(), want, sameEntry) {
		t.Errorf("the snapshot reads with %v and holds %+v; want no problem and %+v", compacted.Problems(),
			compacted.Entries(), want)
	}
	if first, _, _ := bytes.Cut(snapshot, []byte("\n")); len(snapshot) > 0 {
		var fields docLine
		if json.Unmarshal(first, &fields) != nil || fields.Prev != head {
			t.Errorf("the snapshot's first line follows %q; want the list's last hash, %q", fields.Prev, head)
		}
	}
}

// tamperedFile is the ban file FuzzTamper edits: an entry of each subject, a ban that lapses and a lift.
func tamperedFile(t testing.TB) []byte {
	t.Helper()
	data, err := bans.Parse(nil).Append(
		entry(bans.Key, keyA, "spam.repeat", 0),
		entry(bans.Network, "203.0.113.0/24", "network.abuse", time.Minute),
		until(entry(bans.Address, "30402:"+keyB+":a d é", "listing.prohibited", 2*time.Minute), time.Hour),
		entry(bans.Event, idC, "listing.prohibited", 3*time.Minute),
		entry(bans.Hash, hashE, "blob.illegal", 4*time.Minute),
		entry(bans.Vanished, idD, "request.vanish", 5*time.Minute),
		entry(bans.Device, strings.Repeat("1", 64), "device.repeat", 6*time.Minute),
		entry(bans.Held, strings.Repeat("2", 64), "hold.review", 7*time.Minute),
		lift(bans.Key, keyA, 8*time.Minute),
	)
	if err != nil {
		t.Fatal(err)
	}
	return data
}

// tamper is an edit of a ban file in place, which keeps its length: the first two bytes of edit, big-endian, are
// where it starts, as a place in the file, and the rest are written there, as far as the file goes.
func tamper(data, edit []byte) []byte {
	if len(edit) < 3 {
		return slices.Clone(data)
	}
	at := int(binary.BigEndian.Uint16(edit)) % len(data)
	tampered := slices.Clone(data)
	copy(tampered[at:], edit[2:])
	return tampered
}

// tamperAt is an edit that writes text at the place at of a ban file.
func tamperAt(at int, text string) []byte {
	return append(binary.BigEndian.AppendUint16(nil, uint16(at)), text...)
}

// FuzzTamper edits a ban file in place (tamper) and holds Parse to the chain's promise, apart from the code: no line
// that isn't one of the file's own lines, byte for byte, is ever kept, and each such line is reported, as a line
// Parse can't read or as edited, or, when it's the start of a line at the file's end, as torn; so every entry the
// list gives is one the file gave. A line removed from the file's start or its end, as an edit that leaves only
// empty lines there makes, goes unreported, as the doc says the file alone can't show it. Its seeds hold an edit of
// each kind: a value, a hash, a newline, a line's start, and the first line emptied.
func FuzzTamper(f *testing.F) {
	original := tamperedFile(f)
	firstEnd := bytes.IndexByte(original, '\n')
	testkit.CheckSeeds(f, f.Name(),
		tamperAt(30, "b"), tamperAt(firstEnd-10, "0"), tamperAt(firstEnd, "x"), tamperAt(firstEnd+1, "["),
		tamperAt(firstEnd+40, "\n"), tamperAt(len(original)-1, " "), tamperAt(0, strings.Repeat("\n", firstEnd+1)),
	)
	whole := newWholeLine()
	f.Fuzz(func(t *testing.T, edit []byte) {
		tampered := tamper(original, edit)
		list := bans.Parse(tampered)
		problems := map[int]bans.Fault{}
		for _, p := range list.Problems() {
			problems[p.Line] = p.Fault
		}
		own := strings.SplitAfter(string(original), "\n")
		lines, unended := linesByTheDoc(whole, tampered)
		if unended != "" && list.Torn() == 0 {
			lines = append(lines, fileLine{number: strings.Count(string(tampered), "\n") + 1, text: unended})
		}
		for _, line := range lines {
			if fault := problems[line.number]; !slices.Contains(own, line.text+"\n") && fault != bans.Unreadable &&
				fault != bans.Edited {
				t.Errorf("line %d, which isn't one of the file's own, is reported as %q", line.number, fault)
			}
		}
		if list.Torn() > 0 && slices.Contains(own, unended+"\n") {
			t.Errorf("one of the file's own lines left out as torn")
		}
		ownEntries := bans.Parse(original).Entries()
		for _, e := range list.Entries() {
			if !slices.ContainsFunc(ownEntries, func(o bans.Entry) bool { return sameEntry(o, e) }) {
				t.Errorf("an entry the file never gave: %+v", e)
			}
		}
	})
}
