package casejournal_test

import (
	"errors"
	"io/fs"
	"os"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/journal"
)

// threeCases writes a journal of three cases in the harness's folder: report-1 decided, report-2 held and report-3
// received, with a checkpoint between, and gives their numbers. It leaves the store open.
func threeCases(t *testing.T, h *harness) (*casejournal.Store, []cases.TicketNumber) {
	t.Helper()
	store := h.open()
	var numbers []cases.TicketNumber
	for _, id := range []string{"report-1", "report-2", "report-3"} {
		numbers = append(numbers, openCase(t, store, report(id), "system:intake").Number)
		h.clock.Advance(time.Minute)
	}
	moves := []struct {
		case_ int
		to    cases.State
	}{{0, cases.Acknowledged}, {1, cases.Acknowledged}, {0, cases.Reviewing}, {1, cases.Held}, {0, cases.Decided}}
	for index, move := range moves {
		apply(t, store, numbers[move.case_], casejournal.Move(move.to), "staff:alice")
		if index == 2 {
			checkpoint(t, store)
		}
		h.clock.Advance(time.Minute)
	}
	return store, numbers
}

// filesOf is the case files store gives for numbers, failing the test for one it doesn't have.
func filesOf(t *testing.T, store *casejournal.Store, numbers []cases.TicketNumber) []casejournal.CaseFile {
	t.Helper()
	var files []casejournal.CaseFile
	for _, n := range numbers {
		file, found := store.Get(n)
		if !found {
			t.Fatalf("the store has no case %s", n)
		}
		files = append(files, file)
	}
	return files
}

// compact compacts store's journal, failing the test when it can't.
func compact(t *testing.T, store *casejournal.Store) {
	t.Helper()
	if err := store.Compact(); err != nil {
		t.Fatalf("Compact: %v", err)
	}
}

func TestOpenRebuildsTheIndexFromTheJournal(t *testing.T) {
	h := newHarness(t)
	store, numbers := threeCases(t, h)
	before := filesOf(t, store, numbers)
	closeStore(t, store)
	store = h.open()
	defer store.Close()
	if after := filesOf(t, store, numbers); !reflect.DeepEqual(after, before) {
		t.Errorf("after reopening, the cases are\n%+v\nwant them as they were\n%+v", after, before)
	}
	if before[0].Case.State() != cases.Decided || before[1].Case.State() != cases.Held ||
		before[2].Case.State() != cases.Received {
		t.Errorf("the cases stand %s, %s and %s; want decided, held and received", before[0].Case.State(),
			before[1].Case.State(), before[2].Case.State())
	}
}

func TestCompactKeepsTheCasesAndTheChain(t *testing.T) {
	h := newHarness(t)
	store, numbers := threeCases(t, h)
	before := filesOf(t, store, numbers)
	compact(t, store)
	if after := filesOf(t, store, numbers); !reflect.DeepEqual(after, before) {
		t.Fatalf("after compacting, the cases are\n%+v\nwant them as they were\n%+v", after, before)
	}
	lines := h.lines()
	ops := []string{}
	for _, l := range lines[1:] {
		ops = append(ops, opOf(l))
	}
	if want := []string{"checkpoint", "snapshot", "snapshot", "snapshot", "checkpoint"}; !slices.Equal(ops, want) {
		t.Fatalf("the compacted journal's lines are %v, want %v", ops, want)
	}
	report := verified(t, store)
	// The old journal's lines: 3 opens, 5 moves and a checkpoint, then the checkpoint Compact signs them with, 10;
	// then a snapshot of each case, and the checkpoint that signs them.
	if report.Lines != 5 || report.Last.Seq != 14 || report.Checkpoint.Seq != 14 {
		t.Errorf("Verify checked %d lines, the last numbered %d, the last checkpoint %d; want 5, 14 and 14",
			report.Lines, report.Last.Seq, report.Checkpoint.Seq)
	}
	h.clock.Advance(time.Minute)
	apply(t, store, numbers[2], casejournal.Move(cases.Acknowledged), "staff:bob")
	closeStore(t, store)
	store = h.open()
	defer store.Close()
	before[2].Case.Trail = append(before[2].Case.Trail, cases.Step{State: cases.Acknowledged, At: h.clock.Now()})
	if after := filesOf(t, store, numbers); !reflect.DeepEqual(after, before) {
		t.Errorf("after compacting, a move and reopening, the cases are\n%+v\nwant\n%+v", after, before)
	}
	if got := verified(t, store); got.Last.Seq != 16 || got.Checkpoint.Seq != 16 {
		t.Errorf("after a move and Close, the last line is numbered %d and the last checkpoint %d, want 16 for both",
			got.Last.Seq, got.Checkpoint.Seq)
	}
}

func TestACompactedJournalStartsWithTheCheckpointOfTheOneItReplaced(t *testing.T) {
	h := newHarness(t)
	store, _ := threeCases(t, h)
	defer store.Close()
	checkpoint(t, store)
	old := h.lines()
	compact(t, store)
	if lines := h.lines(); lines[1] != old[len(old)-1] {
		t.Errorf("the compacted journal's first line isn't the old journal's last checkpoint, as it was")
	}
}

// opOf is the op a line names.
func opOf(l string) string {
	_, rest, _ := strings.Cut(l, `"op":"`)
	op, _, _ := strings.Cut(rest, `"`)
	return op
}

func TestOpenRefusesACompactedJournalChanged(t *testing.T) {
	tests := []struct {
		name    string
		edit    func(lines []string) []string
		line    int
		problem casejournal.Error
	}{
		{"its first checkpoint removed", func(lines []string) []string { return slices.Delete(lines, 1, 2) }, 2,
			casejournal.ErrUnlinked},
		{"a snapshot changed", changed(3, `"reason":"spam.repeat"`, `"reason":"spam.repeal"`), 3,
			casejournal.ErrEdited},
		{"a snapshot changed, and every line after it hashed again", func(lines []string) []string {
			lines[2] = rehash(strings.Replace(lines[2], `"reason":"spam.repeat"`, `"reason":"spam.repeal"`, 1))
			return rechain(lines, 4)
		}, 6, casejournal.ErrSignature},
		{"its last checkpoint removed", func(lines []string) []string { return lines[:len(lines)-1] }, 6,
			casejournal.ErrShort},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			h := newHarness(t)
			store, _ := threeCases(t, h)
			compact(t, store)
			if err := store.Close(); err != nil {
				t.Fatal(err)
			}
			h.write(test.edit(h.lines()))
			_, err := casejournal.Open(h.options())
			found := breakOf(t, err)
			if found.Line != test.line || !errors.Is(err, test.problem) {
				t.Errorf("Open found line %d: %v; want line %d: %v", found.Line, found.Problem, test.line,
					test.problem)
			}
		})
	}
}

func TestVerifyReportsACompactedJournalCutShortUpToItsFirstCheckpoint(t *testing.T) {
	// The compacted journal is the old one's last checkpoint, 10, on line 2 of the file; a snapshot of each case, on
	// lines 3 to 5; and the checkpoint that signs them, 14, on line 6, which is removed while the store runs.
	h := newHarness(t)
	store, _ := threeCases(t, h)
	defer store.Close()
	compact(t, store)
	lines := h.lines()
	h.write(lines[:len(lines)-1])
	report, err := store.Verify()
	if found := breakOf(t, err); found.Line != 3 || !errors.Is(err, casejournal.ErrShort) {
		t.Errorf("Verify found line %d: %v; want line 3, the first after the first checkpoint: %v", found.Line,
			found.Problem, casejournal.ErrShort)
	}
	if report.Lines != 1 || report.Checkpoint.Seq != 10 || report.Last.Seq != 10 {
		t.Errorf("Verify checked %d lines, the last numbered %d, the last checkpoint %d; want 1, 10 and 10",
			report.Lines, report.Last.Seq, report.Checkpoint.Seq)
	}
}

func TestOpenRefusesAJournalCutAtACheckpoint(t *testing.T) {
	h := newHarness(t)
	store, _ := threeCases(t, h)
	closeStore(t, store)
	lines := h.lines()
	// Line 8 is the checkpoint after the third move, and line 9 the fourth move.
	if opOf(lines[7]) != "checkpoint" {
		t.Fatalf("line 8 is a %s, want the checkpoint", opOf(lines[7]))
	}
	h.write(append(lines[:1:1], lines[7:]...))
	_, err := casejournal.Open(h.options())
	if found := breakOf(t, err); found.Line != 3 || !errors.Is(err, casejournal.ErrUnlinked) {
		t.Errorf("Open found line %d: %v; want line 3: %v", found.Line, found.Problem, casejournal.ErrUnlinked)
	}
}

func TestCompactOfAnEmptyJournalWritesNothing(t *testing.T) {
	h := newHarness(t)
	store := h.open()
	defer store.Close()
	compact(t, store)
	if got := verified(t, store); got.Lines != 0 {
		t.Errorf("Compact of an empty journal wrote %d lines, want none", got.Lines)
	}
}

// errFault is the error a step of faultyFiles fails with.
var errFault = errors.New("a step the test failed")

// faults are how many more times each step of faultyFiles fails, as a test sets them.
type faults struct {
	renames, folderSyncs, reads int
}

// faultyFiles are the system's files, whose renames, folder syncs and reads of a whole file fail while faults has any
// of them left, each failure taking one off.
type faultyFiles struct {
	journal.Files
	faults *faults
}

func (f faultyFiles) OpenFile(path string, flag int, mode fs.FileMode) (journal.File, error) {
	if flag == os.O_RDONLY && fails(&f.faults.reads) {
		return nil, errFault
	}
	return f.Files.OpenFile(path, flag, mode)
}

func (f faultyFiles) Rename(from, to string) error {
	if fails(&f.faults.renames) {
		return errFault
	}
	return f.Files.Rename(from, to)
}

func (f faultyFiles) SyncDir(dir string) error {
	if fails(&f.faults.folderSyncs) {
		return errFault
	}
	return f.Files.SyncDir(dir)
}

// fails reports whether a step with left failures to go fails, taking one off.
func fails(left *int) bool {
	if *left == 0 {
		return false
	}
	*left--
	return true
}

func TestACompactionThatFailsLeavesAJournalThatChecks(t *testing.T) {
	// threeCases writes 9 lines, and Compact signs them with the 10th; the compacted journal holds that checkpoint, a
	// snapshot of each case and the checkpoint that signs them, the 14th. So the next change is the 11th line after
	// the old journal, and the 15th after the compacted one.
	tests := []struct {
		name    string
		faults  faults
		refused int    // how many changes after the compaction are refused, while the journal can't be read back
		last    uint64 // the number of the line the next change writes
	}{
		{"the rename fails, and the old journal stays", faults{renames: 1}, 0, 11},
		{"the folder sync fails, with the compacted journal in place", faults{folderSyncs: 1}, 0, 15},
		{"the folder sync fails, and reading the journal back", faults{folderSyncs: 1, reads: 1}, 0, 15},
		{"the folder sync fails, and reading the journal back twice", faults{folderSyncs: 1, reads: 2}, 1, 15},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			h := newHarness(t)
			left := &faults{}
			h.files = faultyFiles{journal.SystemFiles(), left}
			store, numbers := threeCases(t, h)
			*left = test.faults
			if err := store.Compact(); !errors.Is(err, errFault) {
				t.Fatalf("Compact gave %v, want the failed step's error", err)
			}
			for range test.refused {
				_, err := store.Apply(numbers[2], casejournal.Move(cases.Acknowledged), "staff:bob")
				if !errors.Is(err, errFault) {
					t.Fatalf("a change while the journal can't be read back gave %v, want the read's error", err)
				}
			}
			verified(t, store)
			apply(t, store, numbers[2], casejournal.Move(cases.Acknowledged), "staff:bob")
			if got := verified(t, store); got.Last.Seq != test.last {
				t.Errorf("the change after the compaction is line %d, want %d", got.Last.Seq, test.last)
			}
			before := filesOf(t, store, numbers)
			closeStore(t, store)
			store = h.open()
			defer store.Close()
			if after := filesOf(t, store, numbers); !reflect.DeepEqual(after, before) {
				t.Errorf("after reopening, the cases are\n%+v\nwant them as they were\n%+v", after, before)
			}
		})
	}
}

func TestAfterACompactionThatFailsAJournalEndingWithAnotherLineIsWrittenToByNothing(t *testing.T) {
	// threeCases writes 9 lines, the 7th a checkpoint, on line 8 of the file; Compact signs them with the 10th, and
	// its rename fails, so the old journal stays, and reading it back fails, so the store can't tell which journal is
	// in place. Then the 10th line is taken off, cutting the file short, or with spaces, which change no line's
	// meaning, keeping its length: the journal ends with the 9th, neither the store's last line nor the compaction's
	// closing checkpoint.
	endings := []struct {
		name string
		end  func(written []string) []string
	}{
		{"cut short", func(written []string) []string { return slices.Clone(written[:len(written)-1]) }},
		{"at the same length", func(written []string) []string {
			cut := slices.Clone(written[:len(written)-1])
			last := len(cut) - 1
			cut[last] = strings.Replace(cut[last], `{"seq"`,
				"{"+strings.Repeat(" ", len(written[len(written)-1])+1)+`"seq"`, 1)
			return cut
		}},
	}
	tests := []struct {
		name  string
		write func(store *casejournal.Store, numbers []cases.TicketNumber) error
	}{
		{"OpenCase", func(store *casejournal.Store, _ []cases.TicketNumber) error {
			_, err := store.OpenCase(report("report-4"), "system:intake")
			return err
		}},
		{"Apply", func(store *casejournal.Store, numbers []cases.TicketNumber) error {
			_, err := store.Apply(numbers[2], casejournal.Move(cases.Acknowledged), "staff:bob")
			return err
		}},
		{"Checkpoint", func(store *casejournal.Store, _ []cases.TicketNumber) error { return store.Checkpoint() }},
		{"Compact", func(store *casejournal.Store, _ []cases.TicketNumber) error { return store.Compact() }},
	}
	for _, ending := range endings {
		for _, test := range tests {
			t.Run(ending.name+", "+test.name, func(t *testing.T) {
				h := newHarness(t)
				left := &faults{}
				h.files = faultyFiles{journal.SystemFiles(), left}
				store, numbers := threeCases(t, h)
				defer store.Close()
				*left = faults{renames: 1, reads: 1}
				if err := store.Compact(); !errors.Is(err, errFault) {
					t.Fatalf("Compact gave %v, want the failed rename's error", err)
				}
				written := h.lines()
				h.write(ending.end(written))
				before := h.lines()
				err := test.write(store, numbers)
				if found := breakOf(t, err); found.Line != 9 || !errors.Is(err, casejournal.ErrShort) {
					t.Errorf("%s gave line %d: %v; want line 9, the first after the last checkpoint: %v", test.name,
						found.Line, found.Problem, casejournal.ErrShort)
				}
				if after := h.lines(); !slices.Equal(after, before) {
					t.Errorf("%s wrote after a line the store didn't write: %d lines, want %d", test.name, len(after),
						len(before))
				}
				if got, _ := store.Get(numbers[2]); got.Case.State() != cases.Received {
					t.Errorf("a refused change left the case %s, want it received", got.Case.State())
				}
				// With the journal the store wrote in place again, it tells which it is, and writes after its last
				// line.
				h.write(written)
				apply(t, store, numbers[2], casejournal.Move(cases.Acknowledged), "staff:bob")
				if got := verified(t, store); got.Last.Seq != 11 {
					t.Errorf("the change after the journal is put back is line %d, want 11", got.Last.Seq)
				}
			})
		}
	}
}
