package listing_test

import (
	"errors"
	"slices"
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

// built builds a profile, text, as p.json, with the package's rules and inForce, the catalogue in force, or none.
func built(text string, inForce *catalogue.Catalogue) (*chain.Chain, error) {
	loaded, err := profile.Load(fstest.MapFS{"p.json": {Data: []byte(text)}}, "p.json")
	if err != nil {
		return nil, err
	}
	var rules profile.Registry
	listing.Register(&rules, inForce)
	return profile.Build(loaded, profile.Deps{Rules: &rules})
}

// listingsProfile is a made-up profile for listings: their area, their photos, their category and their price, the
// two last checking them against the catalogue in force.
const listingsProfile = `{
  "v": 1,
  "reasons": {"ruleRefs": true, "held": "waiting for a moderator"},
  "rules": [
    {"rule": "geochain", "options": {"kinds": [30402], "lengths": [3, 6]}},
    {"rule": "mediaurls", "options": {"kinds": [30402], "prefixes": ["https://blobs.example.org/"], "max": 3}},
    {"rule": "catalogue", "options": {"kinds": [30402]}},
    {"rule": "price", "options": {"kinds": [30402], "currencies": ["XYZ"],
     "frequencies": ["month"], "maxDigits": 10, "maxDecimals": 2, "outside": "hold",
     "words": {"missing": "add a price"}}}
  ]
}`

func TestRegisterMakesTheRulesAProfileNames(t *testing.T) {
	c, err := built(listingsProfile, marketCatalogue(t))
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
	market := marketCatalogue(t)
	tests := []struct {
		name    string
		rule    string // the profile's one rule
		inForce *catalogue.Catalogue
		want    strict.Errors
	}{
		{"no catalogue in force", `{"rule": "catalogue", "options": {"kinds": [30402]}}`, nil,
			strict.Errors{{Path: "$.rules[0].options", Problem: listing.NoCatalogue}}},
		{"no catalogue in force, for a price", `{"rule": "price", "options": {"kinds": [30402], "currencies": ["XYZ"]}}`,
			nil, strict.Errors{{Path: "$.rules[0].options", Problem: listing.NoCatalogue}}},
		{"a catalogue file of its own, which the program gives instead",
			`{"rule": "catalogue", "options": {"kinds": [30402], "file": "@catalogue.json"}}`, market,
			strict.Errors{{Path: "$.rules[0].options.file", Problem: strict.UnknownKey}}},
		{"a price's catalogue file of its own",
			`{"rule": "price", "options": {"kinds": [30402], "file": "@catalogue.json", "currencies": ["XYZ"]}}`, market,
			strict.Errors{{Path: "$.rules[0].options.file", Problem: strict.UnknownKey}}},
		{"the catalogue written in", `{"rule": "catalogue", "options": {"kinds": [30402], "catalogue": {}}}`, market,
			strict.Errors{{Path: "$.rules[0].options.catalogue", Problem: strict.UnknownKey}}},
		{"every fault of a price at once",
			`{"rule": "price", "options": {"maxDigits": 0, "maxDecimals": -1, "words": {"form": "two\nlines"}}}`, nil,
			strict.Errors{
				{Path: "$.rules[0].options.words.form", Problem: profile.BadWords},
				{Path: "$.rules[0].options.kinds", Problem: listing.NoKinds},
				{Path: "$.rules[0].options", Problem: listing.NoCatalogue},
				{Path: "$.rules[0].options.currencies", Problem: listing.NoCurrencies},
				{Path: "$.rules[0].options.maxDigits", Problem: listing.BadMaxDigits},
				{Path: "$.rules[0].options.maxDecimals", Problem: listing.BadMaxDecimals},
			}},
		{"a catalogue rule's words", `{"rule": "catalogue", "options": {"kinds": [30402],
			"words": {"label": "a label [catalogue.label]"}}}`, market,
			strict.Errors{{Path: "$.rules[0].options.words.label", Problem: profile.BadWords}}},
		{"a geochain's lengths and words",
			`{"rule": "geochain", "options": {"kinds": [30402], "lengths": [6, 3],
			"words": {"cell": "two\nlines"}}}`, nil,
			strict.Errors{
				{Path: "$.rules[0].options.words.cell", Problem: profile.BadWords},
				{Path: "$.rules[0].options.lengths", Problem: listing.BadLengths},
			}},
		{"a mediaurls with no servers", `{"rule": "mediaurls", "options": {"kinds": [30402], "max": 1}}`, nil,
			strict.Errors{{Path: "$.rules[0].options.prefixes", Problem: listing.NoPrefixes}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			_, err := built(`{"v": 1, "rules": [`+test.rule+`]}`, test.inForce)
			if got, _ := errors.AsType[strict.Errors](err); !slices.Equal(got, test.want) {
				t.Errorf("got %v, want %v", err, test.want)
			}
		})
	}
}
