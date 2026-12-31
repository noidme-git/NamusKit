package listing_test

import (
	"errors"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/geohash"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy/listing"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// The words a GeoChain gives when its profile gives none.
const (
	cellWords    = "an area tag isn't a cell of an accepted length"
	chainWords   = "area tags aren't one place's cells"
	missingWords = "an area tag is missing at one length"
)

// geoChain is a GeoChain for listings, over cells of 3 to 6, requiring all of them when all is true.
func geoChain(t *testing.T, all bool) *listing.GeoChain {
	t.Helper()
	r, err := listing.NewGeoChain(listing.GeoChainConfig{Kinds: []nostr.Kind{listingKind}, Lengths: [2]int{3, 6},
		All: all})
	if err != nil {
		t.Fatalf("got %v, want a rule", err)
	}
	return r
}

// cells are g tags, one for each cell.
func cells(values ...string) [][]string {
	tags := make([][]string, len(values))
	for index, value := range values {
		tags[index] = []string{"g", value}
	}
	return tags
}

// places are fifty made-up places spread over the globe, each as its cells from length 3 to 6.
func places(t *testing.T) [][]string {
	t.Helper()
	var chains [][]string
	for index := range 50 {
		point := geohash.Point{Latitude: -60 + float64(index)*2.4, Longitude: -170 + float64(index)*6.8}
		cell, err := geohash.Encode(point, 6)
		if err != nil {
			t.Fatal(err)
		}
		chain, err := geohash.Chain(cell, 3)
		if err != nil {
			t.Fatal(err)
		}
		chains = append(chains, chain)
	}
	return chains
}

func TestGeoChainTakesOnePlacesCells(t *testing.T) {
	for _, all := range []bool{false, true} {
		r := geoChain(t, all)
		for _, chain := range places(t) {
			if v, has := check(r, seeded(t, input(listingKind, cells(chain...)...))); has {
				t.Errorf("all %v, %v: got %v, want no objection", all, chain, v)
			}
		}
	}
	r := geoChain(t, false)
	for _, some := range [][]string{nil, {"tdr"}, {"tdr1w", "tdr"}, {"tdr1wx"}} {
		if v, has := check(r, seeded(t, input(listingKind, cells(some...)...))); has {
			t.Errorf("%v: got %v, want no objection when every length isn't required", some, v)
		}
	}
}

func TestGeoChainRefusesCellsThatAreNotOnePlacesChain(t *testing.T) {
	var fifty []string
	for _, chain := range places(t) {
		fifty = append(fifty, chain...)
	}
	tests := []struct {
		name  string
		all   bool
		cells []string
		want  string // the rule, after "geochain."
	}{
		{"a length-7 cell", false, []string{"tdr", "tdr1", "tdr1w", "tdr1wx", "tdr1wxy"}, "cell"},
		{"a length-2 cell", false, []string{"td", "tdr"}, "cell"},
		{"not a cell", false, []string{"tdra"}, "cell"},
		{"a cell in capitals", false, []string{"TDR"}, "cell"},
		{"a chain that disagrees", false, []string{"tdr", "tdr1", "tdr2x"}, "chain"},
		{"two cells at one length", false, []string{"tdr", "tdq"}, "chain"},
		{"one cell twice", false, []string{"tdr1", "tdr1"}, "chain"},
		{"fifty places", false, fifty, "chain"},
		{"a length missing", true, []string{"tdr", "tdr1", "tdr1wx"}, "missing"},
		{"no cells", true, nil, "missing"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			v, has := check(geoChain(t, test.all), seeded(t, input(listingKind, cells(test.cells...)...)))
			words := map[string]string{"cell": cellWords, "chain": chainWords, "missing": missingWords}[test.want]
			if want := refusal(words, "geochain."+test.want, "g"); !has || v != want {
				t.Errorf("got %v (%v), want %v", v, has, want)
			}
		})
	}
}

func TestGeoChainReadsOnlyItsKindsAndTag(t *testing.T) {
	r := geoChain(t, true)
	if v, has := check(r, seeded(t, input(1, cells("TDR")...))); has {
		t.Errorf("got %v, want no opinion on a kind the rule doesn't read", v)
	}
	other, err := listing.NewGeoChain(listing.GeoChainConfig{ID: "area", Kinds: []nostr.Kind{listingKind},
		Lengths: [2]int{4, 5}, All: true, Tag: "cell", Words: listing.GeoChainWords{Missing: "say where"}})
	if err != nil {
		t.Fatal(err)
	}
	in := input(listingKind, []string{"g", "TDR"}, []string{"cell", "tdr1"})
	if v, want := first(check(other, seeded(t, in))), refusal("say where", "area.missing", "cell"); v != want {
		t.Errorf("got %v, want %v", v, want)
	}
}

func TestNewGeoChainRefusesWhatItCantRun(t *testing.T) {
	tests := []struct {
		name   string
		config listing.GeoChainConfig
		want   strict.Errors
	}{
		{"no kinds", listing.GeoChainConfig{Lengths: [2]int{3, 6}},
			strict.Errors{{Path: "$.kinds", Problem: listing.NoKinds}}},
		{"lengths backwards", listing.GeoChainConfig{Kinds: []nostr.Kind{listingKind}, Lengths: [2]int{6, 3}},
			strict.Errors{{Path: "$.lengths", Problem: listing.BadLengths}}},
		{"no lengths", listing.GeoChainConfig{Kinds: []nostr.Kind{listingKind}},
			strict.Errors{{Path: "$.lengths", Problem: listing.BadLengths}}},
		{"a length past a cell's", listing.GeoChainConfig{Kinds: []nostr.Kind{listingKind}, Lengths: [2]int{3, 13}},
			strict.Errors{{Path: "$.lengths", Problem: listing.BadLengths}}},
		{"a tag a reason can't name", listing.GeoChainConfig{Kinds: []nostr.Kind{listingKind},
			Lengths: [2]int{3, 6}, Tag: "G"}, strict.Errors{{Path: "$.tag", Problem: listing.BadTag}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			_, err := listing.NewGeoChain(test.config)
			if got, _ := errors.AsType[strict.Errors](err); !slices.Equal(got, test.want) {
				t.Errorf("got %v, want %v", err, test.want)
			}
		})
	}
}
