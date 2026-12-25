package cases_test

import (
	"errors"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/cases"
)

// TestWithEvidenceAddsTheReferencesACaseDoesntHold: WithEvidence gives a copy with each reference the case doesn't
// hold yet after those it holds, in the order given, and leaves the case as it was; it refuses a reference that isn't
// one (BadRef), giving no case.
func TestWithEvidenceAddsTheReferencesACaseDoesntHold(t *testing.T) {
	c := cases.Case{ID: "report-1", Evidence: []cases.SealedRef{"sealed:a", "sealed:b"}}
	tests := []struct {
		name string
		refs []cases.SealedRef
		want []cases.SealedRef
		err  error
	}{
		{"new references, after those it holds", []cases.SealedRef{"sealed:c", "sealed:d"},
			[]cases.SealedRef{"sealed:a", "sealed:b", "sealed:c", "sealed:d"}, nil},
		{"one it holds, and one it doesn't", []cases.SealedRef{"sealed:b", "sealed:c", "sealed:c"},
			[]cases.SealedRef{"sealed:a", "sealed:b", "sealed:c"}, nil},
		{"none", nil, []cases.SealedRef{"sealed:a", "sealed:b"}, nil},
		{"a reference with a space", []cases.SealedRef{"sealed:c", "sealed: d"}, nil, cases.BadRef},
		{"an empty reference", []cases.SealedRef{""}, nil, cases.BadRef},
		{"a reference too long", []cases.SealedRef{cases.SealedRef(strings.Repeat("r", 129))}, nil, cases.BadRef},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, err := c.WithEvidence(test.refs...)
			if !errors.Is(err, test.err) || !slices.Equal(got.Evidence, test.want) {
				t.Errorf("WithEvidence gave %v (%v), want %v (%v)", got.Evidence, err, test.want, test.err)
			}
			if !slices.Equal(c.Evidence, []cases.SealedRef{"sealed:a", "sealed:b"}) {
				t.Errorf("WithEvidence changed the case it was given: %v", c.Evidence)
			}
		})
	}
	if got, err := (cases.Case{ID: "report-2"}).WithEvidence(); err != nil || got.Evidence != nil {
		t.Errorf("a case with no evidence, given none, holds %v (%v), want none", got.Evidence, err)
	}
}
