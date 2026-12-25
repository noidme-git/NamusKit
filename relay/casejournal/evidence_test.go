package casejournal_test

import (
	"errors"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/cases"
)

// TestEvidenceAddsReferencesToACase: Evidence adds each reference a case doesn't hold yet after those it holds, in
// the order given, and keeps them when the journal is replayed, reopened or compacted.
func TestEvidenceAddsReferencesToACase(t *testing.T) {
	want := []cases.SealedRef{"sealed:evidence-1", "sealed:evidence-2", "sealed:seal-1", "sealed:seal-2"}
	tests := []struct {
		name   string
		replay func(t *testing.T, h *harness, store *casejournal.Store) *casejournal.Store
	}{
		{"as written", func(_ *testing.T, _ *harness, store *casejournal.Store) *casejournal.Store {
			return store
		}},
		{"reopened", func(t *testing.T, h *harness, store *casejournal.Store) *casejournal.Store {
			closeStore(t, store)
			return h.open()
		}},
		{"compacted, then reopened", func(t *testing.T, h *harness, store *casejournal.Store) *casejournal.Store {
			compact(t, store)
			closeStore(t, store)
			return h.open()
		}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			h := newHarness(t)
			store := h.open()
			n := openCase(t, store, report("report-1"), "system:intake").Number
			file := apply(t, store, n, casejournal.Evidence("sealed:seal-1", "sealed:evidence-2", "sealed:seal-2"),
				"system:executor")
			if !slices.Equal(file.Case.Evidence, want) {
				t.Errorf("Evidence gave a case with %v, want %v", file.Case.Evidence, want)
			}
			store = test.replay(t, h, store)
			defer closeStore(t, store)
			if kept, _ := store.Get(n); !slices.Equal(kept.Case.Evidence, want) {
				t.Errorf("the case holds %v, want %v", kept.Case.Evidence, want)
			}
		})
	}
}

// TestEvidenceRefusesWhatIsntReferences: Evidence refuses, writing nothing, none, more than 64, and a reference that
// isn't 1 to 128 ASCII letters, digits, and - _ . or :.
func TestEvidenceRefusesWhatIsntReferences(t *testing.T) {
	many := make([]cases.SealedRef, 65)
	for i := range many {
		many[i] = cases.SealedRef("sealed:part-" + strings.Repeat("x", i+1))
	}
	tests := []struct {
		name string
		refs []cases.SealedRef
	}{
		{"none", nil},
		{"65", many},
		{"a reference with a space", []cases.SealedRef{"sealed:seal 1"}},
		{"an address", []cases.SealedRef{"jane@example.org"}},
		{"a reference too long", []cases.SealedRef{cases.SealedRef(strings.Repeat("r", 129))}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			h := newHarness(t)
			store := h.open()
			defer closeStore(t, store)
			file := openCase(t, store, report("report-1"), "system:intake")
			before := verified(t, store).Lines
			if _, err := store.Apply(file.Number, casejournal.Evidence(test.refs...), "system:executor"); !errors.Is(
				err, casejournal.ErrEvidence) {
				t.Errorf("Evidence gave %v, want %v", err, casejournal.ErrEvidence)
			}
			if got := verified(t, store).Lines; got != before {
				t.Errorf("refused evidence wrote %d lines, want none", got-before)
			}
		})
	}
}

// TestEvidenceGivesAShreddedCaseMaterialAgain: evidence added to a case whose material was shredded is material it
// holds again, so it's no longer shredded, and Shred records it once that's gone too.
func TestEvidenceGivesAShreddedCaseMaterialAgain(t *testing.T) {
	h := newHarness(t)
	store, file := shredded(t, h)
	defer closeStore(t, store)
	file = apply(t, store, file.Number, casejournal.Evidence("sealed:seal-1"), "system:executor")
	if !file.Shredded.IsZero() || !slices.Equal(file.Case.Evidence, []cases.SealedRef{"sealed:seal-1"}) {
		t.Errorf("the case holds %v, shredded at %v; want the new evidence alone, and not shredded",
			file.Case.Evidence, file.Shredded)
	}
	h.clock.Advance(time.Hour)
	file = apply(t, store, file.Number, casejournal.Shred(), "system:retention")
	if file.Shredded.IsZero() || file.Case.Evidence != nil {
		t.Errorf("shredded again, the case holds %v, shredded at %v; want none, and shredded",
			file.Case.Evidence, file.Shredded)
	}
}

// TestOpenRefusesEvidenceTheStoreDoesntWrite: a journal whose evidence line names no reference, or one that isn't a
// reference, is damaged at that line.
func TestOpenRefusesEvidenceTheStoreDoesntWrite(t *testing.T) {
	// The journal: line 2 opens a case, line 3 adds evidence to it, and line 4 is Close's checkpoint.
	tests := []struct {
		name     string
		from, to string
	}{
		{"evidence that names no reference, hashed again", `"data":{"refs":["sealed:seal-1"]}`,
			`"data":{"refs":[]}`},
		{"evidence with no list, hashed again", `"data":{"refs":["sealed:seal-1"]}`, `"data":{}`},
		{"a reference with a space, hashed again", `"sealed:seal-1"`, `"sealed:seal 1"`},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			h := newHarness(t)
			store := h.open()
			n := openCase(t, store, report("report-1"), "system:intake").Number
			apply(t, store, n, casejournal.Evidence("sealed:seal-1"), "system:executor")
			closeStore(t, store)
			lines := h.lines()
			changed := slices.Clone(lines)
			changed[2] = rehash(strings.Replace(changed[2], test.from, test.to, 1))
			if slices.Equal(changed, lines) {
				t.Fatal("the edit changed nothing")
			}
			h.write(changed)
			store, err := casejournal.Open(h.options())
			if err == nil {
				store.Close()
				t.Fatal("Open took the line")
			}
			if found := breakOf(t, err); found.Line != 3 || !errors.Is(err, casejournal.ErrDamaged) {
				t.Errorf("Open found line %d: %v; want line 3: %v", found.Line, found.Problem, casejournal.ErrDamaged)
			}
		})
	}
}
