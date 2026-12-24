package casejournal_test

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// start is when the tests' clocks start.
var start = time.Date(2026, 12, 1, 9, 0, 0, 0, time.UTC)

// Values the tests' cases name: keys and hashes as 64 lowercase hex digits.
var (
	keyA  = strings.Repeat("a", 64)
	keyB  = strings.Repeat("b", 64)
	blobC = strings.Repeat("c", 64)
	idD   = strings.Repeat("d", 64)
)

// report is a report with id as its raw ID, about the key keyA, whose reporter and evidence are in the sealed store.
func report(id string) cases.Case {
	return cases.Case{
		ID:       id,
		Kind:     cases.Report,
		Subject:  cases.Subject{Type: cases.SubjectKey, Value: keyA},
		Reason:   "spam.repeat",
		Reporter: "sealed:reporter-1",
		Evidence: []cases.SealedRef{"sealed:evidence-1", "sealed:evidence-2"},
	}
}

// harness is a store's folder and clock in a test.
type harness struct {
	t     *testing.T
	dir   string
	clock *testkit.ManualClock
}

// newHarness makes a folder for a store, and a clock at start.
func newHarness(t *testing.T) *harness {
	t.Helper()
	return &harness{t: t, dir: t.TempDir(), clock: testkit.NewManualClock(start)}
}

// options are the store's options in the harness's folder, on its clock.
func (h *harness) options() casejournal.Options {
	return casejournal.Options{Dir: h.dir, Name: "cases", Now: h.clock.Now, Random: testkit.Random("casejournal")}
}

// open opens the store, failing the test when it can't.
func (h *harness) open() *casejournal.Store {
	h.t.Helper()
	store, err := casejournal.Open(h.options())
	if err != nil {
		h.t.Fatalf("Open: %v", err)
	}
	return store
}

// path is the journal's file.
func (h *harness) path() string {
	return filepath.Join(h.dir, "cases")
}

// lines are the journal's lines, its header first, each without its newline.
func (h *harness) lines() []string {
	h.t.Helper()
	data, err := os.ReadFile(h.path())
	if err != nil {
		h.t.Fatal(err)
	}
	return strings.Split(strings.TrimSuffix(string(data), "\n"), "\n")
}

// write puts lines in the journal's place, each with its newline.
func (h *harness) write(lines []string) {
	h.t.Helper()
	if err := os.WriteFile(h.path(), []byte(strings.Join(lines, "\n")+"\n"), 0o600); err != nil {
		h.t.Fatal(err)
	}
}

// openCase opens c in store, failing the test when it can't.
func openCase(t *testing.T, store *casejournal.Store, c cases.Case, by casejournal.Actor) casejournal.CaseFile {
	t.Helper()
	file, err := store.OpenCase(c, by)
	if err != nil {
		t.Fatalf("OpenCase: %v", err)
	}
	return file
}

// apply applies op to the case numbered n in store, failing the test when it can't.
func apply(t *testing.T, store *casejournal.Store, n cases.TicketNumber, op casejournal.Op,
	by casejournal.Actor) casejournal.CaseFile {
	t.Helper()
	file, err := store.Apply(n, op, by)
	if err != nil {
		t.Fatalf("Apply: %v", err)
	}
	return file
}

// closeStore closes store, failing the test when it can't.
func closeStore(t *testing.T, store *casejournal.Store) {
	t.Helper()
	if err := store.Close(); err != nil {
		t.Fatalf("Close: %v", err)
	}
}
