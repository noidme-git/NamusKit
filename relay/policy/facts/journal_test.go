package facts_test

import (
	"bytes"
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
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

// failingFiles are the system's files, whose writes fail while failing is set, as a full disk's do.
type failingFiles struct {
	journal.Files
	failing bool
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
	store.SetAddress(addressOf(alice, "phone"), policy.AddressFacts{Category: "phones", Published: start})
	if _, held := store.Held(idOf(bob, listing("bike", 1))); !held {
		t.Error("a hold the disk refused isn't answered: the store must answer as the chain decided")
	}
	disk.failing = false
	store.SetAddress(addressOf(alice, "car"), policy.AddressFacts{Category: "cars", Published: start})
	want := answers(store)
	if err := store.Close(); err != nil {
		t.Fatalf("Close: %v", err)
	}
	if got := answers(open(t, options(o.Dir, clock))); !slices.Equal(got, want) {
		t.Errorf("after the disk refused two writes, the store opened again answers\n%s\nwant\n%s", lines(got),
			lines(want))
	}
	if len(logged) != 2 {
		t.Errorf("logged %q, want a line for each write the disk refused", logged)
	}
	for _, line := range logged {
		for _, secret := range []string{alice.Signer.PublicKey(), bob.Signer.PublicKey(),
			idOf(bob, listing("bike", 1)), "bike", "phones"} {
			if strings.Contains(line, secret) {
				t.Errorf("the log line %q gives a fact", line)
			}
		}
	}
}
