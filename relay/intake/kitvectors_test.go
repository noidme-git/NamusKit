package intake_test

import (
	"errors"
	"reflect"
	"testing"

	"github.com/noidme-git/NamusKit/relay/intake"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/vectors"
)

// catalogueInput is a catalogue's document as its operator signs it, with the languages a device prefers, the one
// preferred first, and the IDs of the reasons it requires.
type catalogueInput struct {
	Document  string   `json:"document"`
	Languages []string `json:"languages"`
	Required  []string `json:"required"`
}

// catalogueExpect is what the kit makes of a document: the language it picked and what it offers a person reporting
// each kind of subject; or, for a document it refuses, the error invalidCatalogue.
type catalogueExpect struct {
	Language string                    `json:"language"`
	Kinds    map[string]catalogueOffer `json:"kinds"`
	Error    string                    `json:"error"`
}

// catalogueOffer is what a person reporting one kind of subject is offered: the first reasons, then the groups.
type catalogueOffer struct {
	First  []catalogueReason `json:"first"`
	Groups []catalogueGroup  `json:"groups"`
}

// catalogueGroup is a group of reasons under its title.
type catalogueGroup struct {
	Reasons []catalogueReason `json:"reasons"`
	Title   string            `json:"title"`
}

// catalogueReason is a reason as a person is offered it, in the language picked: its summary empty when it has none.
type catalogueReason struct {
	ID      string `json:"id"`
	Summary string `json:"summary"`
	Title   string `json:"title"`
}

// subjectKinds are the four kinds of subject a catalogue offers reasons for, by the names the kit gives them.
var subjectKinds = []intake.SubjectKind{intake.Person, intake.Item, intake.Message, intake.Media}

// offerOf is what ReasonsFor offers, as the kit writes an offer.
func offerOf(first []intake.Reason, groups []intake.Group) catalogueOffer {
	reasonsOf := func(reasons []intake.Reason) []catalogueReason {
		offered := []catalogueReason{}
		for _, reason := range reasons {
			offered = append(offered, catalogueReason{ID: reason.ID, Summary: reason.Summary, Title: reason.Title})
		}
		return offered
	}
	offer := catalogueOffer{First: reasonsOf(first), Groups: []catalogueGroup{}}
	for _, group := range groups {
		offer.Groups = append(offer.Groups, catalogueGroup{Reasons: reasonsOf(group.Reasons), Title: group.Title})
	}
	return offer
}

// ParseCatalogue takes the catalogues the kit takes and refuses those it refuses, so an intake checks reports
// against the catalogue people's devices show: it picks the kit's language from a device's preferences, and offers
// the kit's reasons, in the kit's order and words, for each kind of subject. The kit has written the area, so a run
// without it fails.
func TestCatalogueVectors(t *testing.T) {
	vectors.Require(t, "catalogue").Run(t, func(t *testing.T, c vectors.Case) {
		var input catalogueInput
		var expect catalogueExpect
		c.Decode(t, &input, &expect)
		got, err := intake.ParseCatalogue([]byte(input.Document),
			intake.CatalogueOptions{Languages: input.Languages, Required: input.Required})
		switch {
		case expect.Error != "":
			var refusals strict.Errors
			if expect.Error != "invalidCatalogue" {
				t.Fatalf("the kit refuses the document as %q, which this test doesn't know", expect.Error)
			}
			if !errors.As(err, &refusals) || len(refusals) == 0 {
				t.Fatalf("ParseCatalogue = %v; the kit refuses the document, so want its refusals", err)
			}
		case err != nil:
			t.Fatalf("ParseCatalogue: %v; the kit takes the document", err)
		default:
			offers := map[string]catalogueOffer{}
			for _, kind := range subjectKinds {
				offers[string(kind)] = offerOf(got.ReasonsFor(kind))
			}
			if got.Language != expect.Language {
				t.Errorf("ParseCatalogue picked the language %q; the kit picks %q", got.Language, expect.Language)
			}
			if !reflect.DeepEqual(offers, expect.Kinds) {
				t.Errorf("ReasonsFor offers %+v; the kit offers %+v", offers, expect.Kinds)
			}
		}
	})
}
