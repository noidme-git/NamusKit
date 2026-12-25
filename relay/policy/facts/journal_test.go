package facts_test

import (
	"bytes"
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/facts"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// journalLines are the lines of the store's journal in dir after its header.
func journalLines(t *testing.T, dir string) int {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(dir, facts.JournalName))
	if err != nil {
		t.Fatal(err)
	}
	return bytes.Count(data, []byte("\n")) - 1
}

func TestATornTailReplaysToTheLastWholeWrite(t *testing.T) {
	clock := testkit.NewManualClock(noon)
	o := options(t.TempDir(), clock)
	store := open(t, o)
	commitMorning(store)
	want := answers(store)
	store.Hold(carol.Input(desk, noon), heldReasons)
	if err := store.Close(); err != nil {
		t.Fatalf("Close: %v", err)
	}
	// A crash halfway through the hold's line: carol's first sighting and her desk are one write.
	path := filepath.Join(o.Dir, facts.JournalName)
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	last := bytes.LastIndexByte(data[:len(data)-1], '\n') + 1
	if err := os.WriteFile(path, data[:last+(len(data)-last)/2], 0o600); err != nil {
		t.Fatal(err)
	}

	again := open(t, o)
	if got := answers(again); !slices.Equal(got, want) {
		t.Errorf("after a torn write the store answers\n%s\nwant, as before the write\n%s", lines(got), lines(want))
	}
	again.Hold(carol.Input(desk, noon.Add(time.Minute)), heldReasons)
	if err := again.Close(); err != nil {
		t.Fatalf("Close: %v", err)
	}
	third := open(t, o)
	if at, seen := third.FirstSeen(carol.Signer.PublicKey()); !seen || !at.Equal(noon.Add(time.Minute)) {
		t.Errorf("carol first seen %v (%v), want the write after the torn one, at %v", at, seen,
			noon.Add(time.Minute))
	}
	if _, held := third.Held(idOf(carol, desk)); !held {
		t.Error("the desk isn't held: the write after a torn one was lost")
	}
}

func TestTheJournalIsCompactedAtItsBound(t *testing.T) {
	clock := testkit.NewManualClock(noon)
	o := options(t.TempDir(), clock)
	o.Bound = 8
	store := open(t, o)
	for hour := range 50 {
		store.SetAddress(addressOf(alice, "phone"), policy.AddressFacts{Category: "phones", Published: start,
			Expires: start.Add(time.Duration(hour+1) * time.Hour)})
		if held := journalLines(t, o.Dir); held > o.Bound {
			t.Fatalf("after %d writes the journal holds %d lines, over its bound of %d", hour+1, held, o.Bound)
		}
	}
	commitMorning(store)
	want := answers(store)
	if err := store.Close(); err != nil {
		t.Fatalf("Close: %v", err)
	}
	if got := answers(open(t, o)); !slices.Equal(got, want) {
		t.Errorf("after compactions the store answers\n%s\nbefore them\n%s", lines(got), lines(want))
	}
}

func TestTheJournalGrowsToTwiceItsFactsBeforeACompaction(t *testing.T) {
	clock := testkit.NewManualClock(noon)
	o := options(t.TempDir(), clock)
	o.Bound = 4
	store := open(t, o)
	// Twenty addresses: twenty facts, so a snapshot takes twenty lines, and the journal grows to forty before it's
	// compacted again, rather than being compacted at every write.
	for index := range 20 {
		store.SetAddress(addressOf(alice, strings.Repeat("x", index+1)), policy.AddressFacts{Category: "phones"})
	}
	for range 19 {
		store.SetAddress(addressOf(alice, "x"), policy.AddressFacts{Category: "cars"})
	}
	if held := journalLines(t, o.Dir); held != 39 {
		t.Errorf("the journal holds %d lines, want 39: none compacted below twice the facts", held)
	}
	store.SetAddress(addressOf(alice, "x"), policy.AddressFacts{Category: "homes"})
	if held := journalLines(t, o.Dir); held != 20 {
		t.Errorf("the journal holds %d lines, want 20: compacted at twice the facts", held)
	}
}

func TestALapsedTallyIsForgottenAtACompaction(t *testing.T) {
	clock := testkit.NewManualClock(noon)
	o := options(t.TempDir(), clock)
	o.Bound = 4
	store := open(t, o)
	// Alice's new listings today, which lapse at midnight, and bob's listings accepted, which never lapse.
	aliceToday, bobsFirsts := "quota:new:"+alice.Signer.PublicKey(), "hold:first:"+bob.Signer.PublicKey()
	midnight := time.Date(2026, 12, 25, 0, 0, 0, 0, time.UTC)
	store.SetTally(aliceToday, policy.Tally{N: 2, Lapses: midnight})
	store.SetTally(bobsFirsts, policy.Tally{N: 1})
	clock.Advance(midnight.Sub(noon))
	// One address written again and again: the journal grows past its bound and twice its facts, and is compacted.
	for hour := range 8 {
		store.SetAddress(addressOf(alice, "phone"), policy.AddressFacts{Category: "phones",
			Expires: midnight.Add(time.Duration(hour+1) * time.Hour)})
	}
	if held := journalLines(t, o.Dir); held >= 10 {
		t.Fatalf("the journal holds %d lines: it was never compacted", held)
	}
	if err := store.Close(); err != nil {
		t.Fatalf("Close: %v", err)
	}
	reopened := open(t, o)
	if got := reopened.Tally(aliceToday); got != (policy.Tally{}) {
		t.Errorf("after a compaction past its lapse, the day's tally comes back %+v, want none", got)
	}
	if got, want := reopened.Tally(bobsFirsts), (policy.Tally{N: 1}); got != want {
		t.Errorf("a tally that never lapses comes back %+v, want %+v", got, want)
	}
}

// failingFiles are the system's files, whose writes fail while failing is set, as a full disk's do, and whose renames
// fail while renamesFail is set, as in a folder the store may no longer change. Refused counts what they refused.
type failingFiles struct {
	journal.Files
	failing     bool
	renamesFail bool
	refused     int
}

// Rename moves the file at from over the one at to as the system does, unless renames fail: then it refuses as
// os.Rename does, naming both paths.
func (f *failingFiles) Rename(from, to string) error {
	if f.renamesFail {
		f.refused++
		return &os.LinkError{Op: "rename", Old: from, New: to, Err: fs.ErrPermission}
	}
	return f.Files.Rename(from, to)
}

// OpenFile opens the file at path as the system does, with writes that fail while the files are failing.
func (f *failingFiles) OpenFile(path string, flag int, mode fs.FileMode) (journal.File, error) {
	file, err := f.Files.OpenFile(path, flag, mode)
	if err != nil {
		return nil, err
	}
	return failingFile{File: file, files: f}, nil
}

// failingFile is a file whose writes fail while its files are failing.
type failingFile struct {
	journal.File
	files *failingFiles
}

// errDiskFull is the error a failing file's writes give.
var errDiskFull = errors.New("no space left on device")

func (f failingFile) Write(data []byte) (int, error) {
	if f.files.failing {
		f.files.refused++
		return 0, errDiskFull
	}
	return f.File.Write(data)
}

func TestAWriteTheDiskRefusedIsRecordedWithTheNext(t *testing.T) {
	clock := testkit.NewManualClock(noon)
	o := options(t.TempDir(), clock)
	disk := &failingFiles{Files: journal.SystemFiles()}
	o.Files = disk
	var logged []string
	o.Log = func(line string) { logged = append(logged, line) }
	store := open(t, o)
	store.Accept(alice.Input(note(0), start))
	disk.failing = true
	store.Hold(bob.Input(listing("bike", 1), start.Add(time.Minute)), heldReasons)
	if _, held := store.Held(idOf(bob, listing("bike", 1))); !held {
		t.Error("a hold the disk refused isn't answered: the store must answer as the chain decided")
	}
	disk.failing = false
	store.SetAddress(addressOf(alice, "phone"), policy.AddressFacts{Category: "phones", Published: start})
	want := answers(store)
	if err := store.Close(); err != nil {
		t.Fatalf("Close: %v", err)
	}
	if got := answers(open(t, options(o.Dir, clock))); !slices.Equal(got, want) {
		t.Errorf("after the disk refused a write, the store opened again answers\n%s\nwant\n%s", lines(got),
			lines(want))
	}
	if len(logged) != 1 {
		t.Errorf("logged %q, want a line for the write the disk refused", logged)
	}
	checkLogGivesNoFact(t, logged, o.Dir)
}

func TestWhileTheDiskRefusesSnapshotTriesBackOffToTheBound(t *testing.T) {
	clock := testkit.NewManualClock(noon)
	o := options(t.TempDir(), clock)
	o.Bound = 5
	disk := &failingFiles{Files: journal.SystemFiles()}
	o.Files = disk
	var logged []string
	o.Log = func(line string) { logged = append(logged, line) }
	store := open(t, o)
	commitMorning(store)
	carols := func(from, to int) {
		for index := from; index < to; index++ {
			store.SetAddress(addressOf(carol, strconv.Itoa(index)), policy.AddressFacts{Category: "homes"})
		}
	}
	// Twelve writes the disk refuses. The first leaves the journal behind, and the second tries a snapshot. Each try
	// that fails doubles the writes before the next, from one up to the bound of five: tries at the second, third,
	// fifth and ninth writes. Each try costs work in proportion to every fact, so one a write would hold up every
	// write after it.
	disk.failing = true
	carols(0, 12)
	if disk.refused != 5 {
		t.Errorf("the disk was asked %d times, want 5: the first write, then snapshots at the 2nd, 3rd, 5th and 9th",
			disk.refused)
	}
	if len(logged) != 5 {
		t.Errorf("logged %d lines, want one for each time the disk refused: %q", len(logged), logged)
	}
	if live := store.Live(carol.Signer.PublicKey(), "homes"); live != 12 {
		t.Errorf("%d of the writes the disk refused are answered, want all 12, from memory", live)
	}

	// The wait stops growing at the bound: the try after the ninth write's is five writes on, at the fourteenth.
	carols(12, 13)
	if disk.refused != 5 {
		t.Errorf("by the 13th write the disk was asked %d times, want 5: the next try waits the bound", disk.refused)
	}
	// The disk takes writes again: that try records every write the journal missed.
	disk.failing = false
	carols(13, 14)
	want := answers(store)
	if err := store.Close(); err != nil {
		t.Fatalf("Close: %v", err)
	}
	again := open(t, options(o.Dir, clock))
	if got := answers(again); !slices.Equal(got, want) {
		t.Errorf("once a snapshot succeeded, the store opened again answers\n%s\nwant\n%s", lines(got), lines(want))
	}
	if live := again.Live(carol.Signer.PublicKey(), "homes"); live != 14 {
		t.Errorf("after a restart %d of carol's writes are kept, want 14: the try at the 14th records them", live)
	}
	if len(logged) != 5 {
		t.Errorf("logged %d lines, want 5: a snapshot that succeeds logs nothing", len(logged))
	}
	checkLogGivesNoFact(t, logged, o.Dir)
}

func TestASnapshotThatWorksEndsTheWait(t *testing.T) {
	clock := testkit.NewManualClock(noon)
	o := options(t.TempDir(), clock)
	o.Bound = 4
	disk := &failingFiles{Files: journal.SystemFiles()}
	o.Files = disk
	store := open(t, o)
	hour := 0
	phone := func(writes int) {
		for range writes {
			hour++
			store.SetAddress(addressOf(alice, "phone"), policy.AddressFacts{Category: "phones",
				Expires: start.Add(time.Duration(hour) * time.Hour)})
		}
	}
	// The folder refuses renames, so each compaction fails. The journal is due one at its fourth line, and after each
	// that fails the next waits twice as long, from one write up to the bound of four: tries at the 4th, 5th, 7th and
	// 11th writes.
	disk.renamesFail = true
	phone(11)
	if disk.refused != 4 {
		t.Fatalf("the disk refused %d renames, want 4: compactions at the 4th, 5th, 7th and 11th writes", disk.refused)
	}
	// Renames work again: the try four writes on, at the 15th, compacts the journal to its one fact.
	disk.renamesFail = false
	phone(4)
	if held := journalLines(t, o.Dir); held != 1 {
		t.Fatalf("the journal holds %d lines, want 1: the try at the 15th write compacts it", held)
	}
	// Renames fail again. The journal is due a compaction at its fourth line, three writes on, and the wait after it
	// fails starts from one write, as it did at the start, not from the bound the wait had reached: tries at the 3rd,
	// 4th and 6th writes after the compaction that worked.
	disk.renamesFail = true
	phone(6)
	if tries := disk.refused - 4; tries != 3 {
		t.Errorf("in six writes after a compaction worked, the disk refused %d renames, want 3: the 3rd, 4th and 6th "+
			"writes try again, as the first writes did", tries)
	}
}

func TestWritesAfterTheDiskTakesWritesAgainOutlastARestart(t *testing.T) {
	clock := testkit.NewManualClock(noon)
	o := options(t.TempDir(), clock) // the default bound
	disk := &failingFiles{Files: journal.SystemFiles()}
	o.Files = disk
	store := open(t, o)
	commitMorning(store)
	// The disk refuses a write, and the snapshot the next write tries, then takes writes again.
	disk.failing = true
	store.SetAddress(addressOf(carol, "refused"), policy.AddressFacts{Category: "homes"})
	store.SetAddress(addressOf(carol, "refused too"), policy.AddressFacts{Category: "homes"})
	disk.failing = false
	store.Hold(carol.Input(desk, noon), heldReasons)
	for index := range 100 {
		store.SetAddress(addressOf(carol, strconv.Itoa(index)), policy.AddressFacts{Category: "homes"})
	}
	if err := store.Close(); err != nil {
		t.Fatalf("Close: %v", err)
	}
	again := open(t, options(o.Dir, clock))
	if live := again.Live(carol.Signer.PublicKey(), "homes"); live != 102 {
		t.Errorf("after a restart %d of carol's addresses are kept, want all 102", live)
	}
	if _, held := again.Held(idOf(carol, desk)); !held {
		t.Error("after a restart the desk isn't held: the hold made once the disk took writes again was lost")
	}
}

func TestAWriteRefusedAfterCompactionsFailedIsRecordedWithTheNext(t *testing.T) {
	clock := testkit.NewManualClock(noon)
	o := options(t.TempDir(), clock)
	o.Bound = 4
	disk := &failingFiles{Files: journal.SystemFiles()}
	o.Files = disk
	store := open(t, o)
	// The folder refuses renames, so each compaction fails, and the store tries them less often, up to every fourth
	// write; the journal still takes every write.
	disk.renamesFail = true
	for hour := range 20 {
		store.SetAddress(addressOf(alice, "phone"), policy.AddressFacts{Category: "phones",
			Expires: start.Add(time.Duration(hour+1) * time.Hour)})
	}
	// Then the disk refuses a write, and takes the next: that one puts a snapshot in place, whatever the wait between
	// compactions.
	disk.renamesFail, disk.failing = false, true
	store.SetAddress(addressOf(carol, "refused"), policy.AddressFacts{Category: "homes"})
	disk.failing = false
	store.SetAddress(addressOf(carol, "next"), policy.AddressFacts{Category: "homes"})
	want := answers(store)
	if err := store.Close(); err != nil {
		t.Fatalf("Close: %v", err)
	}
	again := open(t, options(o.Dir, clock))
	if got := answers(again); !slices.Equal(got, want) {
		t.Errorf("after a restart the store answers\n%s\nwant\n%s", lines(got), lines(want))
	}
	if live := again.Live(carol.Signer.PublicKey(), "homes"); live != 2 {
		t.Errorf("after a restart %d of carol's addresses are kept, want both: the write after the refused one "+
			"waited for the compactions' next try", live)
	}
}

func TestWritesAfterTheDiskTakesWritesAgainOutlastARestartThoughCompactionsFailed(t *testing.T) {
	clock := testkit.NewManualClock(noon)
	o := options(t.TempDir(), clock)
	o.Bound = 8
	disk := &failingFiles{Files: journal.SystemFiles()}
	o.Files = disk
	store := open(t, o)
	// The folder refuses renames, so each compaction fails, and the wait between them grows to the bound of eight
	// writes; the journal still takes every write, as on a disk with room for a line but not for a snapshot.
	disk.renamesFail = true
	for hour := range 30 {
		store.SetAddress(addressOf(alice, "phone"), policy.AddressFacts{Category: "phones",
			Expires: start.Add(time.Duration(hour+1) * time.Hour)})
	}
	// Then the disk refuses a write, and the snapshot the next write tries, and takes writes again. From the refused
	// write on, every write is in memory alone until a snapshot works, so the tries start again from one write, not
	// from the wait the compactions reached: the write after the refused snapshot puts them all in the journal.
	disk.renamesFail, disk.failing = false, true
	store.SetAddress(addressOf(carol, "refused"), policy.AddressFacts{Category: "homes"})
	store.SetAddress(addressOf(carol, "refused too"), policy.AddressFacts{Category: "homes"})
	disk.failing = false
	for index := range 5 {
		store.SetAddress(addressOf(carol, strconv.Itoa(index)), policy.AddressFacts{Category: "homes"})
	}
	want := answers(store)
	if err := store.Close(); err != nil {
		t.Fatalf("Close: %v", err)
	}
	again := open(t, options(o.Dir, clock))
	if got := answers(again); !slices.Equal(got, want) {
		t.Errorf("after a restart the store answers\n%s\nwant\n%s", lines(got), lines(want))
	}
	if live := again.Live(carol.Signer.PublicKey(), "homes"); live != 7 {
		t.Errorf("after a restart %d of carol's 7 addresses are kept, want all 7: the writes after the refused "+
			"snapshot waited for the wait the compactions reached", live)
	}
}

func TestARenameTheDiskRefusedIsLoggedWithoutItsFolder(t *testing.T) {
	clock := testkit.NewManualClock(noon)
	o := options(t.TempDir(), clock)
	o.Bound = 2
	disk := &failingFiles{Files: journal.SystemFiles()}
	o.Files = disk
	var logged []string
	o.Log = func(line string) { logged = append(logged, line) }
	store := open(t, o)
	disk.renamesFail = true
	for hour := range 4 {
		store.SetAddress(addressOf(alice, "phone"), policy.AddressFacts{Category: "phones",
			Expires: start.Add(time.Duration(hour+1) * time.Hour)})
	}
	if disk.refused == 0 || len(logged) == 0 {
		t.Fatalf("the disk refused %d renames, and %d lines were logged: want a compaction tried and logged",
			disk.refused, len(logged))
	}
	for _, line := range logged {
		if !strings.Contains(line, "rename") {
			t.Errorf("the log line %q doesn't say what failed", line)
		}
	}
	checkLogGivesNoFact(t, logged, o.Dir)
}

// checkLogGivesNoFact fails the test when a line of logged names the store's folder, dir, or gives a fact the tests
// write: a key, an ID, a d tag or a category.
func checkLogGivesNoFact(t *testing.T, logged []string, dir string) {
	t.Helper()
	for _, line := range logged {
		for _, secret := range []string{dir, alice.Signer.PublicKey(), bob.Signer.PublicKey(), carol.Signer.PublicKey(),
			idOf(bob, listing("bike", 1)), "bike", "phones", "homes"} {
			if strings.Contains(line, secret) {
				t.Errorf("the log line %q gives %q", line, secret)
			}
		}
	}
}

func TestRefusedDecisionsPutOffNoSnapshotTry(t *testing.T) {
	tests := []struct {
		name      string
		bound     int
		decisions int // the approvals the disk refuses
		after     int // the writes once the disk takes writes again
	}{
		{"bound 64, six approvals refused, eight writes after", 64, 6, 8},
		// A moderator works through a review queue while the disk is full.
		{"the default bound, fourteen approvals refused, 300 writes after", facts.DefaultBound, 14, 300},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			clock := testkit.NewManualClock(noon)
			o := options(t.TempDir(), clock)
			o.Bound = test.bound
			disk := &failingFiles{Files: journal.SystemFiles()}
			o.Files = disk
			store := open(t, o)
			var queue []string
			for index := range test.decisions {
				in := bob.Input(listing("item "+strconv.Itoa(index), index+1),
					start.Add(time.Duration(index+1)*time.Minute))
				store.Hold(in, heldReasons)
				queue = append(queue, in.Event.ID)
			}
			// The disk refuses a write, and then each approval, which tries a snapshot at once, whether or not one is
			// due: from the refused write on, every write is in memory alone until a snapshot works.
			disk.failing = true
			store.SetAddress(addressOf(carol, "refused"), policy.AddressFacts{Category: "homes"})
			for _, id := range queue {
				if _, err := store.Approve(id); !errors.Is(err, errDiskFull) {
					t.Fatalf("an approval on a full disk: %v, want its error", err)
				}
			}
			// The disk takes writes again. The tries the writes were due go on as paced, so one comes within a few
			// writes and puts every write since the refused one in the journal.
			disk.failing = false
			for index := range test.after {
				store.SetAddress(addressOf(carol, strconv.Itoa(index)), policy.AddressFacts{Category: "homes"})
			}
			if err := store.Close(); err != nil {
				t.Fatalf("Close: %v", err)
			}
			again := open(t, options(o.Dir, clock))
			if kept, made := again.Live(carol.Signer.PublicKey(), "homes"), test.after+1; kept != made {
				t.Errorf("after a restart %d of carol's %d addresses are kept, want all: each refused approval put "+
					"off the next snapshot try", kept, made)
			}
		})
	}
}

func TestADecisionOnceTheDiskTakesWritesAgainIsRecordedAtOnce(t *testing.T) {
	clock := testkit.NewManualClock(noon)
	o := options(t.TempDir(), clock)
	o.Bound = 64
	disk := &failingFiles{Files: journal.SystemFiles()}
	o.Files = disk
	store := open(t, o)
	bike := bob.Input(listing("bike", 1), start.Add(time.Minute))
	store.Hold(bike, heldReasons)
	// The disk refuses forty writes: the snapshots tried at the 2nd, 3rd, 5th, 9th, 17th and 33rd fail, and the next
	// is due 32 writes after the last.
	disk.failing = true
	for index := range 40 {
		store.SetAddress(addressOf(carol, strconv.Itoa(index)), policy.AddressFacts{Category: "homes"})
	}
	// The disk takes writes again. A moderator's approval doesn't wait for that try: it has to be recorded to count,
	// so it tries a snapshot at once, which puts every write before it in the journal.
	disk.failing = false
	if _, err := store.Approve(bike.Event.ID); err != nil {
		t.Fatalf("Approve once the disk takes writes again: %v", err)
	}
	if err := store.Close(); err != nil {
		t.Fatalf("Close: %v", err)
	}
	again := open(t, options(o.Dir, clock))
	if !again.Approved(bike.Event.ID) {
		t.Error("after a restart the approval is gone")
	}
	if live := again.Live(carol.Signer.PublicKey(), "homes"); live != 40 {
		t.Errorf("after a restart %d of carol's 40 addresses are kept, want all", live)
	}
}
