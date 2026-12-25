package main

import (
	"errors"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/gate/budget"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/search/index"
	"github.com/noidme-git/NamusKit/relay/search/query"
)

func TestEveryRefusalIsAReasonAClientReads(t *testing.T) {
	seen := map[refusal]bool{}
	for _, r := range everyRefusal() {
		if seen[r] {
			t.Errorf("%s is listed twice", r)
		}
		seen[r] = true
		if _, _, known := r.wording(); !known {
			t.Errorf("%s has no wording", r)
		}
		for _, w := range []reasons{{ruleRefs: true}, {ruleRefs: false}} {
			for _, field := range []string{"", "price"} {
				if err := w.reason(r, field).Validate(); err != nil {
					t.Errorf("%s about %q, rule refs %v: %v", r, field, w.ruleRefs, err)
				}
			}
		}
		var read wordedRefusal
		if err := read.UnmarshalText([]byte(r)); err != nil || read != wordedRefusal(r) {
			t.Errorf("%s doesn't read back as itself: %v", r, err)
		}
	}
	for _, r := range budgetRefusals() {
		if seen[refusal(r)] {
			t.Errorf("%s is listed twice", r)
		}
		seen[refusal(r)] = true
		for _, w := range []reasons{{ruleRefs: true}, {ruleRefs: false}} {
			reason := w.budget(budget.Decision{Refusal: r, Retry: 1500 * time.Millisecond})
			if err := reason.Validate(); err != nil || reason.Rule == "" != !w.ruleRefs {
				t.Errorf("%s, rule refs %v: %+v, %v", r, w.ruleRefs, reason, err)
			}
		}
		var read wordedRefusal
		if err := read.UnmarshalText([]byte(r)); err != nil || read != wordedRefusal(r) {
			t.Errorf("%s doesn't read back as itself: %v", r, err)
		}
	}
	if got := (reasons{ruleRefs: true}).reason(readOnly, ""); got.String() !=
		"blocked: this relay is read-only [search.read-only]" {
		t.Errorf("the read-only refusal reads %q", got.String())
	}
}

func TestASearchsRefusalNamesWhatRefusedIt(t *testing.T) {
	parser, err := query.NewParser(foldKeys, query.Limits{Words: 2, Extensions: 2,
		Area: query.AreaLimits{Cells: 2}})
	if err != nil {
		t.Fatal(err)
	}
	tests := []struct {
		search string
		want   refusal
		field  string
	}{
		{"cordless drill bits", tooManyWords, ""},
		{"drill a:1 b:2 c:3", tooManyExtensions, ""},
		{"drill sort:near", needsNear, "sort"},
		{"drill within:5", needsNear, "within"},
		{"drill near:tdr1y4 within:5000", tooWide, "within"},
		{"drill price:cheap", badExtension, "price"},
		{"drill sort:new sort:new", badExtension, "sort"},
		{"drill after:not-a-cursor", badExtension, "after"},
	}
	for _, test := range tests {
		t.Run(test.search, func(t *testing.T) {
			_, err := parser.Parse(nostr.Filter{Search: &test.search})
			if err == nil {
				t.Fatal("the parser took it")
			}
			if got, field := refusalOf(err); got != test.want || field != test.field {
				t.Errorf("got %s about %q, want %s about %q", got, field, test.want, test.field)
			}
		})
	}
	if got, field := refusalOf(index.ErrTooCostly); got != tooCostly || field != "" {
		t.Errorf("a search too costly: got %s about %q", got, field)
	}
	if got, field := refusalOf(errors.New("anything else")); got != failed || field != "" {
		t.Errorf("another failure: got %s about %q", got, field)
	}
}
