package listing_test

import (
	"errors"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/catalogue"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy/listing"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// shop is a made-up catalogue: games, with board games and card games; and found items. Card games need a players
// spec, and board games may say they're boxed. It names no price bands, so a price's labels name the standard ones.
const shop = `{
  "v": 1, "version": 1, "namespace": "shop",
  "attributes": [
    {"name": "players", "type": "int", "min": 1, "max": 12},
    {"name": "boxed", "type": "flag"},
    {"name": "year", "type": "year", "min": 1900, "max": 2030}
  ],
  "categories": [
    {"id": "games", "attributes": [{"name": "year"}]},
    {"id": "board-games", "parent": "games", "attributes": [{"name": "boxed"}]},
    {"id": "card-games", "parent": "games", "attributes": [{"name": "players", "required": true}]},
    {"id": "found-items"}
  ]
}`

// shopRule is the catalogue rule over shop, for listings, in its own words.
func shopRule(t *testing.T) *listing.Catalogue {
	t.Helper()
	c, err := catalogue.Parse([]byte(shop), 0)
	if err != nil {
		t.Fatalf("the made-up catalogue: %v", err)
	}
	r, err := listing.NewCatalogue(listing.CatalogueConfig{Kinds: []nostr.Kind{listingKind}, Catalogue: c})
	if err != nil {
		t.Fatalf("got %v, want a rule", err)
	}
	return r
}

func TestCatalogueTakesOneLeafWithItsAncestorsItsLabelsAndItsSpecs(t *testing.T) {
	r := shopRule(t)
	tests := []struct {
		name string
		tags [][]string
	}{
		{"a leaf and its parent", [][]string{{"t", "games"}, {"t", "board-games"}}},
		{"a leaf at the top", [][]string{{"t", "found-items"}}},
		{"a flag and an inherited label", [][]string{{"t", "games"}, {"t", "board-games"}, {"L", "shop"},
			{"l", "boxed", "shop"}, {"l", "year:1995", "shop"}}},
		{"a required attribute's spec, with no label", [][]string{{"t", "games"}, {"t", "card-games"},
			{"spec", "players", "4"}}},
		{"a required attribute's spec beside its label", [][]string{{"t", "games"}, {"t", "card-games"},
			{"spec", "players", "4"}, {"L", "shop"}, {"l", "players:4", "shop"}}},
		{"a priced listing's band label, as the kits write it", [][]string{{"t", "found-items"},
			{"price", "150", "XYZ"}, {"L", "shop"}, {"l", "price:XYZ:100", "shop"}}},
		{"the band labels of a price's range", [][]string{{"t", "found-items"}, {"price", "150", "XYZ"},
			{"price_max", "600"}, {"L", "shop"}, {"l", "price:XYZ:100", "shop"}, {"l", "price:XYZ:200", "shop"},
			{"l", "price:XYZ:500", "shop"}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if v, has := check(r, seeded(t, input(listingKind, test.tags...))); has {
				t.Errorf("got %v, want no objection", v)
			}
		})
	}
}

func TestCatalogueRefusesWhatTheCatalogueDoesntTake(t *testing.T) {
	r := shopRule(t)
	const (
		category = "not one category and its parents"
		label    = "a label the category doesn't take"
		required = "a required attribute is missing"
	)
	tests := []struct {
		name string
		tags [][]string
		want string // the rule, after "catalogue."
	}{
		{"another category's attribute", [][]string{{"t", "games"}, {"t", "board-games"}, {"L", "shop"},
			{"l", "players:4", "shop"}}, "label"},
		{"a required attribute with no spec", [][]string{{"t", "games"}, {"t", "card-games"}}, "required"},
		{"a required attribute with only its label", [][]string{{"t", "games"}, {"t", "card-games"}, {"L", "shop"},
			{"l", "players:4", "shop"}}, "required"},
		{"a required attribute's spec with no value", [][]string{{"t", "games"}, {"t", "card-games"},
			{"spec", "players"}}, "required"},
		{"a band the price doesn't reach", [][]string{{"t", "found-items"}, {"price", "150", "XYZ"}, {"L", "shop"},
			{"l", "price:XYZ:500", "shop"}}, "label"},
		{"a band with no price", [][]string{{"t", "found-items"}, {"L", "shop"}, {"l", "price:XYZ:100", "shop"}},
			"label"},
		{"a band label in another namespace", [][]string{{"t", "found-items"}, {"price", "150", "XYZ"},
			{"L", "other"}, {"l", "price:XYZ:100", "other"}}, "label"},
		{"a chain with a gap", [][]string{{"t", "board-games"}}, "category"},
		{"no category", nil, "category"},
		{"two leaves", [][]string{{"t", "games"}, {"t", "board-games"}, {"t", "card-games"}}, "category"},
		{"a topic the catalogue doesn't have", [][]string{{"t", "found-items"}, {"t", "bargain"}}, "category"},
		{"an empty topic", [][]string{{"t", "found-items"}, {"t", ""}}, "category"},
		{"a value out of range", [][]string{{"t", "games"}, {"t", "card-games"}, {"L", "shop"},
			{"l", "players:40", "shop"}}, "label"},
		{"a label in another namespace", [][]string{{"t", "games"}, {"t", "card-games"}, {"L", "shop"},
			{"l", "players:4", "shop"}, {"L", "other"}, {"l", "cheap", "other"}}, "label"},
		{"a label of the category's, marked with a namespace no L names", [][]string{{"t", "games"},
			{"t", "board-games"}, {"L", "shop"}, {"l", "boxed", "other"}}, "label"},
		{"an unmarked label", [][]string{{"t", "found-items"}, {"l", "cheap"}}, "label"},
		{"a label with no L", [][]string{{"t", "games"}, {"t", "card-games"}, {"l", "players:4", "shop"}},
			"label"},
		{"an empty label", [][]string{{"t", "found-items"}, {"L", "shop"}, {"l", "", "shop"}}, "label"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			v, has := check(r, seeded(t, input(listingKind, test.tags...)))
			words := map[string]string{"category": category, "label": label, "required": required}[test.want]
			field := map[string]string{"category": "t", "label": "l", "required": "spec"}[test.want]
			if want := refusal(words, "catalogue."+test.want, field); !has || v != want {
				t.Errorf("got %v (%v), want %v", v, has, want)
			}
		})
	}
}

func TestCatalogueReadsOnlyItsKinds(t *testing.T) {
	if v, has := check(shopRule(t), seeded(t, input(30403, []string{"t", "bargain"}))); has {
		t.Errorf("got %v, want no opinion on a kind the rule doesn't read", v)
	}
}

func TestCatalogueAnswersInItsOwnWordsAndID(t *testing.T) {
	c, _ := catalogue.Parse([]byte(shop), 0)
	r, err := listing.NewCatalogue(listing.CatalogueConfig{ID: "shelf", Kinds: []nostr.Kind{listingKind},
		Catalogue: c, Words: listing.CatalogueWords{Category: "pick a category"}})
	if err != nil {
		t.Fatal(err)
	}
	if r.ID() != "shelf" {
		t.Errorf("got ID %q, want shelf", r.ID())
	}
	v, _ := check(r, seeded(t, input(listingKind)))
	if want := refusal("pick a category", "shelf.category", "t"); v != want {
		t.Errorf("got %v, want %v", v, want)
	}
}

func TestNewCatalogueRefusesWhatItCantRun(t *testing.T) {
	want := strict.Errors{{Path: "$.kinds", Problem: listing.NoKinds}, {Path: "$", Problem: listing.NoCatalogue}}
	_, err := listing.NewCatalogue(listing.CatalogueConfig{})
	if got, _ := errors.AsType[strict.Errors](err); !slices.Equal(got, want) {
		t.Errorf("got %v, want %v", err, want)
	}
}
