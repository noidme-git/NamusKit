package casejournal_test

import (
	"errors"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/cases"
)

// TestTheStoreKeepsToItsBounds: a store keeps at most MaxCases cases and MaxTraces traces, every case's together,
// each in memory for good: past them, opening a case, or tracing one with a value it doesn't have, is refused with
// ErrFull and writes nothing; a trace that adds nothing still passes; a store opened again counts what it replays;
// and one opened with bounds below what its journal holds opens, and takes each change that adds nothing.
func TestTheStoreKeepsToItsBounds(t *testing.T) {
	h := newHarness(t)
	o := h.options()
	o.MaxCases, o.MaxTraces = 2, 3
	store, err := casejournal.Open(o)
	if err != nil {
		t.Fatalf("Open: %v", err)
	}
	// Each case's subject is keyA, which makes a trace of each; a Trace of keyB makes a third, and one of both adds
	// nothing.
	first := openCase(t, store, report("report-1"), "system:intake")
	second := openCase(t, store, report("report-2"), "system:intake")
	apply(t, store, first.Number, casejournal.Trace(casejournal.Traces{Owners: []string{keyB}}), "staff:a")
	apply(t, store, first.Number, casejournal.Trace(casejournal.Traces{Owners: []string{keyA, keyB}}), "staff:a")

	checkRefused := func(when string, store *casejournal.Store) {
		t.Helper()
		written := h.lines()
		if _, err := store.OpenCase(report("report-3"), "system:intake"); !errors.Is(err, casejournal.ErrFull) {
			t.Errorf("%s: a third case: %v, want ErrFull", when, err)
		}
		more := casejournal.Trace(casejournal.Traces{Blobs: []string{blobC}})
		if _, err := store.Apply(second.Number, more, "staff:a"); !errors.Is(err, casejournal.ErrFull) {
			t.Errorf("%s: a fourth trace: %v, want ErrFull", when, err)
		}
		if got := h.lines(); !slices.Equal(got, written) {
			t.Errorf("%s: the refusals wrote %d lines, want none", when, len(got)-len(written))
		}
		if _, found := store.Get(cases.TicketNumberOf("report-3")); found {
			t.Errorf("%s: the store holds the case it refused", when)
		}
	}
	checkRefused("with two cases and three traces", store)
	if err := store.Close(); err != nil {
		t.Fatal(err)
	}
	again, err := casejournal.Open(o)
	if err != nil {
		t.Fatalf("Open again: %v", err)
	}
	checkRefused("opened again", again)
	if err := again.Close(); err != nil {
		t.Fatal(err)
	}

	// A journal that holds more than its bounds still opens, and takes each change that adds nothing.
	o.MaxCases, o.MaxTraces = 1, 2
	lower, err := casejournal.Open(o)
	if err != nil {
		t.Fatalf("Open with lower bounds: %v", err)
	}
	t.Cleanup(func() { lower.Close() })
	checkRefused("opened with lower bounds", lower)
	apply(t, lower, second.Number, casejournal.Move(cases.Acknowledged), "staff:a")
	apply(t, lower, first.Number, casejournal.Trace(casejournal.Traces{Owners: []string{keyB}}), "staff:a")
}

// TestTheStoreTakesDefaultBounds: options that give no bounds take the defaults, which hold far more than a test's
// cases.
func TestTheStoreTakesDefaultBounds(t *testing.T) {
	h := newHarness(t)
	store := h.open()
	t.Cleanup(func() { store.Close() })
	for _, id := range []string{"report-1", "report-2", "report-3"} {
		openCase(t, store, report(id), "system:intake")
	}
}
