package casejournal_test

import (
	"errors"
	"os"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/cases"
)

// shredded writes a journal in the harness's folder in which a report is opened, acknowledged, signed by a
// checkpoint, then shredded by system:retention an hour after it opened. It leaves the store open, and gives the
// case file Shred gave.
func shredded(t *testing.T, h *harness) (*casejournal.Store, casejournal.CaseFile) {
	t.Helper()
	store := h.open()
	file := openCase(t, store, report("report-1"), "system:intake")
	h.clock.Advance(time.Minute)
	apply(t, store, file.Number, casejournal.Move(cases.Acknowledged), "staff:alice")
	checkpoint(t, store)
	h.clock.Advance(59 * time.Minute)
	return store, apply(t, store, file.Number, casejournal.Shred(), "system:retention")
}

// holdsARef reports whether the journal's file holds one of report's references into the sealed store.
func holdsARef(t *testing.T, h *harness) bool {
	t.Helper()
	data, err := os.ReadFile(h.path())
	if err != nil {
		t.Fatal(err)
	}
	return strings.Contains(string(data), "sealed:")
}

func TestShredLeavesTheCaseWithoutItsSealedMaterial(t *testing.T) {
	h := newHarness(t)
	store, file := shredded(t, h)
	defer store.Close()
	if file.Case.Reporter != "" || file.Case.Evidence != nil {
		t.Errorf("a shredded case names its reporter %q and its evidence %v, want neither", file.Case.Reporter,
			file.Case.Evidence)
	}
	if !file.Shredded.Equal(start.Add(time.Hour)) {
		t.Errorf("the case was shredded at %v, want %v", file.Shredded, start.Add(time.Hour))
	}
	if file.Case.State() != cases.Acknowledged || len(file.Case.Trail) != 2 {
		t.Errorf("shredding moved the case: its trail is %v", file.Case.Trail)
	}
	if got, _ := store.Get(file.Number); !reflect.DeepEqual(got, file) {
		t.Errorf("Get gives %+v, want what Shred gave, %+v", got, file)
	}
}

func TestAShreddedCaseStillVerifies(t *testing.T) {
	h := newHarness(t)
	store, file := shredded(t, h)
	if report := verified(t, store); report.Lines != 4 || report.Checkpoint.Seq != 3 {
		t.Errorf("Verify checked %d lines, the last checkpoint %d; want 4 and 3", report.Lines, report.Checkpoint.Seq)
	}
	if !holdsARef(t, h) {
		t.Fatal("the line that opened the case no longer holds its references, as it was written")
	}
	closeStore(t, store)
	store = h.open()
	if got, _ := store.Get(file.Number); !reflect.DeepEqual(got, file) {
		t.Errorf("after reopening, the case is %+v, want it shredded as it was, %+v", got, file)
	}
	compact(t, store)
	verified(t, store)
	if holdsARef(t, h) {
		t.Error("the compacted journal still holds a reference to the shredded material")
	}
	closeStore(t, store)
	store = h.open()
	defer store.Close()
	if got, _ := store.Get(file.Number); !reflect.DeepEqual(got, file) {
		t.Errorf("after compacting and reopening, the case is %+v, want it shredded as it was, %+v", got, file)
	}
}

func TestShredRefusesACaseShreddedAlready(t *testing.T) {
	h := newHarness(t)
	store, file := shredded(t, h)
	defer store.Close()
	before := verified(t, store)
	if _, err := store.Apply(file.Number, casejournal.Shred(), "system:retention"); !errors.Is(err,
		casejournal.ErrShredded) {
		t.Errorf("a second Shred gave %v, want %v", err, casejournal.ErrShredded)
	}
	if after := verified(t, store); after.Lines != before.Lines {
		t.Errorf("a refused Shred wrote %d lines, want none", after.Lines-before.Lines)
	}
}

func TestDetailsNeverEnterTheJournal(t *testing.T) {
	withContact := report("report-1")
	withContact.Reporter = "reporter@example.org"
	withText := report("report-2")
	withText.Evidence = []cases.SealedRef{"the photo shows a phone number"}
	tests := []struct {
		name string
		c    cases.Case
		by   casejournal.Actor
	}{
		{"a contact for a reporter", withContact, "system:intake"},
		{"text for evidence", withText, "system:intake"},
		{"a name for an actor", report("report-3"), "Jane Doe"},
		{"an address for an actor", report("report-4"), "jane@example.org"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			h := newHarness(t)
			store := h.open()
			defer store.Close()
			if _, err := store.OpenCase(test.c, test.by); err == nil {
				t.Fatal("OpenCase took it")
			}
			if got := verified(t, store); got.Lines != 0 {
				t.Errorf("a refused case wrote %d lines, want none", got.Lines)
			}
		})
	}
}
