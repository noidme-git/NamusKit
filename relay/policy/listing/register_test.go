package listing_test

import (
	"errors"
	"slices"
	"strings"
	"testing"
	"testing/fstest"

	"github.com/noidme-git/NamusKit/relay/catalogue"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/chain"
	"github.com/noidme-git/NamusKit/relay/policy/listing"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// built builds a profile, text, as p.json beside market's file, catalogue.json, and a copy of it with a parent the
// catalogue doesn't have, broken.json, with the package's rules and the catalogue's edition atLeast in force.
func built(text string, atLeast int) (*chain.Chain, error) {
	fsys := fstest.MapFS{
		"p.json":         {Data: []byte(text)},
		"catalogue.json": {Data: []byte(market)},
		"broken.json":    {Data: []byte(strings.Replace(market, `"parent": "instruments"`, `"parent": "wind"`, 1))},
	}
	loaded, err := profile.Load(fsys, "p.json")
	if err != nil {
		return nil, err
	}
	var rules profile.Registry
	listing.Register(&rules, atLeast)
	return profile.Build(loaded, profile.Deps{Rules: &rules})
}

// listingsProfile is a made-up profile for listings: their area, their photos, their category and their price, the
// two last reading market's file.
const listingsProfile = `{
  "v": 1,
  "reasons": {"ruleRefs": true, "held": "waiting for a moderator"},
  "rules": [
    {"rule": "geochain", "options": {"kinds": [30402], "lengths": [3, 6]}},
    {"rule": "mediaurls", "options": {"kinds": [30402], "prefixes": ["https://blobs.example.org/"], "max": 3}},
    {"rule": "catalogue", "options": {"kinds": [30402], "file": "@catalogue.json"}},
    {"rule": "price", "options": {"kinds": [30402], "file": "@catalogue.json", "currencies": ["XYZ"],
     "frequencies": ["month"], "maxDigits": 10, "maxDecimals": 2, "outside": "hold",
     "words": {"missing": "add a price"}}}
  ]
}`

func TestRegisterMakesTheRulesAProfileNames(t *testing.T) {
	c, err := built(listingsProfile, 1)
	if err != nil {
		t.Fatal(err)
	}
	tests := []struct {
		name string
		in   policy.Input
		want string // the chain's answer, empty for an acceptance
	}{
		{"a listing every rule takes",
			listed(drums, price("120", "XYZ"), []string{"g", "tdr"}, []string{"g", "tdr1"}), ""},
		{"a cell finer than the profile takes", listed(drums, price("120", "XYZ"), []string{"g", "tdr1234"}),
			"invalid: an area tag isn't a cell of an accepted length [geochain.cell@g]"},
		{"a photo on another server", listed(drums, price("120", "XYZ"), []string{"image", "https://x.example/1"}),
			"invalid: a photo isn't on an accepted photo server [mediaurls.host@image]"},
		{"a chain with a gap", listed([]string{"t", "drums"}, price("120", "XYZ")),
			"invalid: not one category and its parents [catalogue.category@t]"},
		{"no price, in the profile's words", listed(drums), "invalid: add a price [price.missing@price]"},
		{"a price with more digits than the profile takes", listed(drums, price("10000000000", "XYZ")),
			"invalid: a price has more digits than accepted [price.digits@price]"},
		{"a price with more decimals than the profile takes", listed(drums, price("120.001", "XYZ")),
			"invalid: a price has more decimals than accepted [price.decimals@price]"},
		{"a price below its band, in the profile's words for a hold", listed(drums, price("1", "XYZ")),
			"restricted: waiting for a moderator [hold.price]"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := c.Decide(test.in, &policytest.Facts{}).Verdict.String(); got != test.want {
				t.Errorf("answered %q, want %q", got, test.want)
			}
		})
	}
}

func TestRegisterRefusesEachFaultAtItsPath(t *testing.T) {
	tests := []struct {
		name    string
		rule    string // the profile's one rule
		atLeast int
		want    strict.Errors
	}{
		{"a missing catalogue", `{"rule": "catalogue", "options": {"kinds": [30402]}}`, 0,
			strict.Errors{{Path: "$.rules[0].options.file", Problem: listing.NoCatalogue}}},
		{"a missing catalogue, for a price", `{"rule": "price", "options": {"kinds": [30402], "currencies": ["XYZ"]}}`,
			0, strict.Errors{{Path: "$.rules[0].options.file", Problem: listing.NoCatalogue}}},
		{"a catalogue file there isn't",
			`{"rule": "price", "options": {"kinds": [30402], "file": "@missing.json", "currencies": ["XYZ"]}}`, 0,
			strict.Errors{{Path: "$.rules[0].options.file", Problem: profile.UnknownReference}}},
		{"a set in a catalogue's place", `{"rule": "catalogue", "options": {"kinds": [30402], "file": "@colours"}}`, 0,
			strict.Errors{{Path: "$.rules[0].options.file", Problem: listing.NoCatalogue}}},
		{"a catalogue that doesn't parse",
			`{"rule": "catalogue", "options": {"kinds": [30402], "file": "@broken.json"}}`, 0,
			strict.Errors{{Path: "$.rules[0].options.file.categories[1].parent", Problem: catalogue.UnknownParent}}},
		{"a catalogue older than the one in force",
			`{"rule": "catalogue", "options": {"kinds": [30402], "file": "@catalogue.json"}}`, 2,
			strict.Errors{{Path: "$.rules[0].options.file.version", Problem: catalogue.Stale}}},
		{"the catalogue written in", `{"rule": "catalogue", "options": {"kinds": [30402], "catalogue": {}}}`, 0,
			strict.Errors{{Path: "$.rules[0].options.catalogue", Problem: strict.UnknownKey}}},
		{"every fault of a price at once",
			`{"rule": "price", "options": {"maxDigits": 0, "maxDecimals": -1, "words": {"form": "two\nlines"}}}`, 0,
			strict.Errors{
				{Path: "$.rules[0].options.words.form", Problem: profile.BadWords},
				{Path: "$.rules[0].options.kinds", Problem: listing.NoKinds},
				{Path: "$.rules[0].options.file", Problem: listing.NoCatalogue},
				{Path: "$.rules[0].options.currencies", Problem: listing.NoCurrencies},
				{Path: "$.rules[0].options.maxDigits", Problem: listing.BadMaxDigits},
				{Path: "$.rules[0].options.maxDecimals", Problem: listing.BadMaxDecimals},
			}},
		{"a catalogue rule's words", `{"rule": "catalogue", "options": {"kinds": [30402], "file": "@catalogue.json",
			"words": {"label": "a label [catalogue.label]"}}}`, 0,
			strict.Errors{{Path: "$.rules[0].options.words.label", Problem: profile.BadWords}}},
		{"a geochain's lengths and words",
			`{"rule": "geochain", "options": {"kinds": [30402], "lengths": [6, 3],
			"words": {"cell": "two\nlines"}}}`, 0,
			strict.Errors{
				{Path: "$.rules[0].options.words.cell", Problem: profile.BadWords},
				{Path: "$.rules[0].options.lengths", Problem: listing.BadLengths},
			}},
		{"a mediaurls with no servers", `{"rule": "mediaurls", "options": {"kinds": [30402], "max": 1}}`, 0,
			strict.Errors{{Path: "$.rules[0].options.prefixes", Problem: listing.NoPrefixes}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			_, err := built(`{"v": 1, "sets": {"colours": ["red"]}, "rules": [`+test.rule+`]}`, test.atLeast)
			if got, _ := errors.AsType[strict.Errors](err); !slices.Equal(got, test.want) {
				t.Errorf("got %v, want %v", err, test.want)
			}
		})
	}
}
