package casejournal_test

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/cases"
)

// hashKey finds a line's "hash" key and its value, the line's last.
var hashKey = regexp.MustCompile(`,"hash":"([0-9a-f]{64})"}$`)

// rehash is line with its hash made again for what it holds now, as the package's documentation says a hash is made:
// the SHA-256 of the line without its "hash" key.
func rehash(line string) string {
	canonical := hashKey.ReplaceAllString(line, "}")
	sum := sha256.Sum256([]byte(canonical))
	return strings.TrimSuffix(canonical, "}") + `,"hash":"` + hex.EncodeToString(sum[:]) + `"}`
}

// threeLines writes a journal of three lines in the harness's folder: line 2 opens a case, line 3 moves it to
// acknowledged, by staff:alice, a minute later, and line 4 to reviewing, by staff:bob, a minute after that. It leaves
// the store open.
func threeLines(t *testing.T, h *harness) *casejournal.Store {
	t.Helper()
	store := h.open()
	file := openCase(t, store, report("report-1"), "system:intake")
	h.clock.Advance(time.Minute)
	apply(t, store, file.Number, casejournal.Move(cases.Acknowledged), "staff:alice")
	h.clock.Advance(time.Minute)
	apply(t, store, file.Number, casejournal.Move(cases.Reviewing), "staff:bob")
	return store
}

// breakOf is the break err reports, failing the test when it reports none.
func breakOf(t *testing.T, err error) *casejournal.Break {
	t.Helper()
	found, isBreak := errors.AsType[*casejournal.Break](err)
	if !isBreak {
		t.Fatalf("got %v, want a *casejournal.Break", err)
	}
	return found
}

func TestVerifyChecksAJournalAsWritten(t *testing.T) {
	h := newHarness(t)
	store := threeLines(t, h)
	defer closeStore(t, store)
	report, err := store.Verify()
	if err != nil {
		t.Fatalf("Verify: %v", err)
	}
	if report.Lines != 3 || report.Last.Seq != 3 || !report.Last.At.Equal(start.Add(2*time.Minute)) {
		t.Errorf("Verify checked %d lines, the last numbered %d at %v; want 3, the last numbered 3 at %v",
			report.Lines, report.Last.Seq, report.Last.At, start.Add(2*time.Minute))
	}
	if got := hashKey.FindStringSubmatch(h.lines()[3]); got == nil || got[1] != report.Last.Hash {
		t.Errorf("the last line's hash is %v, want the report's %s", got, report.Last.Hash)
	}
	if first, zeros := h.lines()[1], `"prev":"`+strings.Repeat("0", 64)+`"`; !strings.Contains(first, zeros) {
		t.Errorf("the first line doesn't follow 64 zeros, as the documentation says it does")
	}
}

// tampering is an edit to a journal's lines, header first, and the break it makes.
type tampering struct {
	name    string
	edit    func(lines []string) []string
	line    int
	problem casejournal.Error
}

// changed is an edit that replaces old with new on the journal's line numbered at, its header line 1.
func changed(at int, old, new string) func([]string) []string {
	return func(lines []string) []string {
		lines[at-1] = strings.Replace(lines[at-1], old, new, 1)
		return lines
	}
}

// sameLength are edits that keep the file's length, so they can be made while the store has it open.
func sameLength() []tampering {
	later := strconv.FormatInt(start.Add(time.Minute+time.Second).Unix(), 10)
	return []tampering{
		{"an actor changed", changed(3, `"actor":"staff:alice"`, `"actor":"staff:alicf"`), 3, casejournal.ErrEdited},
		{"a time changed", changed(3, strconv.FormatInt(start.Add(time.Minute).Unix(), 10), later), 3,
			casejournal.ErrEdited},
		{"a state changed", changed(4, `"to":"reviewing"`, `"to":"decided"  `), 4, casejournal.ErrEdited},
		{"a changed line hashed again", func(lines []string) []string {
			lines[2] = rehash(strings.Replace(lines[2], "staff:alice", "staff:alicf", 1))
			return lines
		}, 4, casejournal.ErrUnlinked},
	}
}

func TestVerifyFindsAChangedLine(t *testing.T) {
	// Every hash in a journal whose changed lines were hashed and chained again is its own, so only the store's last
	// line shows the change, and with no checkpoint before them the store vouches for none of its lines.
	rewritten := tampering{"two lines changed, and hashed and chained again", func(lines []string) []string {
		lines[2] = rehash(strings.Replace(lines[2], "staff:alice", "staff:alicf", 1))
		return rechain(lines, 4)
	}, 2, casejournal.ErrShort}
	for _, test := range append(sameLength(), rewritten) {
		t.Run(test.name, func(t *testing.T) {
			h := newHarness(t)
			store := threeLines(t, h)
			defer store.Close()
			h.write(test.edit(h.lines()))
			report, err := store.Verify()
			found := breakOf(t, err)
			if found.Line != test.line || !errors.Is(err, test.problem) {
				t.Errorf("Verify found line %d: %v; want line %d: %v", found.Line, found.Problem, test.line,
					test.problem)
			}
			if report.Lines != test.line-2 {
				t.Errorf("Verify checked %d lines before the break, want %d", report.Lines, test.line-2)
			}
		})
	}
}

// forgedClose is a line that moves the case to closed, numbered and chained after line 7 of a journal checkpointed
// wrote, its last, as the store never wrote it.
func forgedClose(lines []string) string {
	added := strings.Replace(lines[6], `"seq":6,`, `"seq":7,`, 1)
	added = prevKey.ReplaceAllString(added, `"prev":"`+hashKey.FindStringSubmatch(lines[6])[1]+`"`)
	return rehash(strings.Replace(added, `"to":"decided"`, `"to":"closed"`, 1))
}

// traceKeyB adds the key keyB to the traces of the case checkpointed opens, by staff:dave.
func traceKeyB(t *testing.T, store *casejournal.Store) {
	t.Helper()
	apply(t, store, cases.TicketNumberOf("report-1"), casejournal.Trace(casejournal.Traces{Owners: []string{keyB}}),
		"staff:dave")
}

func TestALineAddedAfterTheLastComesToLightOnceTheStoreWritesAfterIt(t *testing.T) {
	// Line 6 is a checkpoint and line 7 the store's last line, a move to decided by staff:carol. While the store runs,
	// another writer adds line 8 after it; then the store writes a trace, line 9, after that, and Close a checkpoint.
	tests := []struct {
		name   string
		added  func(lines []string) string
		verify casejournal.Break // what Verify finds once the store has written after the added line
		open   casejournal.Break // what the next Open finds
	}{
		{"a line numbered and chained after the last, as the store never wrote it", forgedClose,
			casejournal.Break{Line: 7, Problem: casejournal.ErrShort},
			casejournal.Break{Line: 9, Problem: casejournal.ErrUnlinked}},
		{"a line that isn't one", func([]string) string { return "x" },
			casejournal.Break{Line: 8, Problem: casejournal.ErrDamaged},
			casejournal.Break{Line: 8, Problem: casejournal.ErrDamaged}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			h := newHarness(t)
			store := checkpointed(t, h)
			lines := h.lines()
			h.write(append(lines, test.added(lines)))
			traceKeyB(t, store)
			report, err := store.Verify()
			if found := breakOf(t, err); found.Line != test.verify.Line || !errors.Is(err, test.verify.Problem) {
				t.Errorf("Verify found line %d: %v; want line %d: %v", found.Line, found.Problem, test.verify.Line,
					test.verify.Problem)
			}
			if report.Lines != test.verify.Line-2 || report.Checkpoint.Seq != 5 {
				t.Errorf("Verify checked %d lines, the last checkpoint numbered %d; want %d and 5", report.Lines,
					report.Checkpoint.Seq, test.verify.Line-2)
			}
			closeStore(t, store)
			reopened, err := casejournal.Open(h.options())
			if err == nil {
				reopened.Close()
				t.Fatal("Open took the journal, want it refused")
			}
			if found := breakOf(t, err); found.Line != test.open.Line || !errors.Is(err, test.open.Problem) {
				t.Errorf("Open found line %d: %v; want line %d: %v", found.Line, found.Problem, test.open.Line,
					test.open.Problem)
			}
		})
	}
}

func TestACompactionWritesTheFileAnewWithoutALineAddedAfterTheLast(t *testing.T) {
	h := newHarness(t)
	store := checkpointed(t, h)
	defer store.Close()
	lines := h.lines()
	h.write(append(lines, forgedClose(lines)))
	traceKeyB(t, store)
	if err := store.Compact(); err != nil {
		t.Fatalf("Compact: %v", err)
	}
	verified(t, store)
	if strings.Contains(strings.Join(h.lines(), "\n"), `"to":"closed"`) {
		t.Error("the compacted journal holds the line added after the last")
	}
	if file, _ := store.Get(cases.TicketNumberOf("report-1")); file.Case.State() != cases.Decided {
		t.Errorf("the case is %s, want decided, as the store wrote it", file.Case.State())
	}
}

// subjectKeys finds the subject in a line that opens a case, {"type":…,"value":…}, and its two keys.
var subjectKeys = regexp.MustCompile(`"subject":\{("type":"[^"]*"),("value":"[^"]*")\}`)

func TestAHashCoversWhatALineMeansAndItsDataAsWritten(t *testing.T) {
	// Line 2 opens the case, its data the case; line 3 moves it, by staff:alice.
	tests := []struct {
		name string
		edit func(lines []string) []string
		line int // the line Open finds edited; 0 when it takes the journal
	}{
		{"spaces between a line's keys", changed(3, `,"actor":`, ` ,  "actor" : `), 0},
		{"a line's own keys in another order", changed(3, `"actor":"staff:alice","op":"move"`,
			`"op":"move","actor":"staff:alice"`), 0},
		{"a letter of a line's own value written as an escape", changed(3, `"staff:alice"`, `"st\u0061ff:alice"`),
			0},
		{"spaces in its data", changed(2, `"subject":{`, `"subject": { `), 0},
		{"the keys in its data in another order", func(lines []string) []string {
			lines[1] = subjectKeys.ReplaceAllString(lines[1], `"subject":{$2,$1}`)
			return lines
		}, 2},
		{"a letter in its data written as an escape", changed(2, `"spam.repeat"`, `"sp\u0061m.repeat"`), 2},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			h := newHarness(t)
			closeStore(t, threeLines(t, h))
			edited := test.edit(h.lines())
			if slices.Equal(edited, h.lines()) {
				t.Fatal("the edit found nothing to change")
			}
			h.write(edited)
			store, err := casejournal.Open(h.options())
			if test.line == 0 {
				if err != nil {
					t.Fatalf("Open: %v, want the journal taken: the line means what it did", err)
				}
				closeStore(t, store)
				return
			}
			if err == nil {
				store.Close()
				t.Fatal("Open took the journal, want the line found edited")
			}
			if found := breakOf(t, err); found.Line != test.line || !errors.Is(err, casejournal.ErrEdited) {
				t.Errorf("Open found line %d: %v; want line %d: %v", found.Line, found.Problem, test.line,
					casejournal.ErrEdited)
			}
		})
	}
}

func TestOpenRefusesAChangedJournal(t *testing.T) {
	tests := append(sameLength(),
		tampering{"a line removed", func(lines []string) []string { return slices.Delete(lines, 2, 3) }, 3,
			casejournal.ErrUnlinked},
		tampering{"two lines swapped", func(lines []string) []string {
			lines[2], lines[3] = lines[3], lines[2]
			return lines
		}, 3, casejournal.ErrUnlinked},
		tampering{"the first line removed", func(lines []string) []string { return slices.Delete(lines, 1, 2) }, 2,
			casejournal.ErrUnlinked},
		tampering{"a line that isn't JSON", changed(3, `{"seq"`, `["seq"`), 3, casejournal.ErrDamaged},
		tampering{"a line without its hash", func(lines []string) []string {
			lines[2] = hashKey.ReplaceAllString(lines[2], "}")
			return lines
		}, 3, casejournal.ErrDamaged},
		tampering{"a move the states don't allow, hashed again", func(lines []string) []string {
			lines[3] = rehash(strings.Replace(lines[3], `"to":"reviewing"`, `"to":"closed"`, 1))
			return lines
		}, 4, casejournal.ErrDamaged},
		tampering{"a move naming its case as a person may type it, hashed again", func(lines []string) []string {
			number := cases.TicketNumberOf("report-1").String()
			lines[2] = rehash(strings.Replace(lines[2], `"case":"`+number, `"case":"`+strings.ToLower(number), 1))
			return lines
		}, 3, casejournal.ErrDamaged},
	)
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			h := newHarness(t)
			closeStore(t, threeLines(t, h))
			h.write(test.edit(h.lines()))
			store, err := casejournal.Open(h.options())
			if err == nil {
				store.Close()
				t.Fatal("Open took a changed journal")
			}
			found := breakOf(t, err)
			if found.Line != test.line || !errors.Is(err, test.problem) {
				t.Errorf("Open found line %d: %v; want line %d: %v", found.Line, found.Problem, test.line,
					test.problem)
			}
			if strings.Contains(err.Error(), "staff:") || strings.Contains(err.Error(), "R-") {
				t.Errorf("the error %q repeats what a line holds", err)
			}
		})
	}
}
