package rank_test

import (
	"os"
	"reflect"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/catalogue"
	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/search/doc"
	"github.com/noidme-git/NamusKit/relay/search/rank"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// listingsTemplate is the search profile template for a marketplace's listings.
const listingsTemplate = "../../templates/search/listings.json"

// searchProfile is a search profile as a search relay reads it: the catalogue, beside the profile, whose namespace
// its labels are in; how an event becomes a document; and how documents rank.
type searchProfile struct {
	V         int         `json:"v"`
	Catalogue config.Ref  `json:"catalogue"`
	Doc       doc.Spec    `json:"doc"`
	Rank      rank.Params `json:"rank"`
}

// readListingsTemplate reads the template strictly, as a relay reads its profiles, failing the test when it can't.
func readListingsTemplate(t *testing.T) searchProfile {
	t.Helper()
	data, err := os.ReadFile(listingsTemplate)
	if err != nil {
		t.Fatal(err)
	}
	var profile searchProfile
	if err := strict.DecodeFile(data, &profile, config.RefuseInlineKeys()); err != nil {
		t.Fatalf("the template isn't read strictly: %v", err)
	}
	return profile
}

func TestTheListingsTemplate(t *testing.T) {
	got := readListingsTemplate(t)
	var file config.Ref
	if err := file.UnmarshalText([]byte("@catalogue.json")); err != nil {
		t.Fatal(err)
	}
	want := searchProfile{
		V:         1,
		Catalogue: file,
		Doc:       doc.Spec{Kinds: []nostr.Kind{30402}, Hide: []string{"sold"}},
		Rank: rank.Params{
			Weights: map[doc.Field]float64{doc.Title: 3, doc.Summary: 2, doc.Content: 1, doc.Location: 1,
				doc.Attributes: 1},
			K1:       1.2,
			B:        0.75,
			HalfLife: config.Duration(14 * day),
			Orders:   []rank.Order{rank.Relevance, rank.Newest, rank.PriceAscending, rank.PriceDescending, rank.Nearest},
		},
	}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("the template reads as\n%+v\nwant\n%+v", got, want)
	}
	if _, err := rank.New(got.Rank); err != nil {
		t.Errorf("the template's ranking doesn't run: %v", err)
	}
}

func TestTheListingsTemplateHidesSoldListingsAndKeepsItsCataloguesLabels(t *testing.T) {
	profile := readListingsTemplate(t)
	shop, err := catalogue.Parse([]byte(`{"v": 1, "version": 1, "namespace": "shop", "categories": [{"id": "tools"}]}`),
		0)
	if err != nil {
		t.Fatal(err)
	}
	builder, err := doc.NewBuilder(profile.Doc, shop.Namespace(), strings.Fields)
	if err != nil {
		t.Fatalf("the template's documents can't be built: %v", err)
	}
	for _, test := range []struct {
		status string
		hidden bool
	}{
		{"active", false},
		{"sold", true},
	} {
		event := nostr.Event{ID: strings.Repeat("01", 32), PubKey: strings.Repeat("ab", 32), CreatedAt: 1767312000,
			Kind: 30402, Tags: [][]string{
				{"d", "drill-7"}, {"title", "Cordless drill"}, {"published_at", "1767225600"}, {"status", test.status},
				{"L", "shop"}, {"l", "power:cordless", "shop"}, {"L", "other"}, {"l", "colour:red", "other"},
			}}
		got, err := builder.Doc(event)
		if err != nil {
			t.Fatalf("%s: %v", test.status, err)
		}
		if got.Hidden != test.hidden {
			t.Errorf("a listing %s is hidden: %v, want %v", test.status, got.Hidden, test.hidden)
		}
		if want := []string{"power:cordless"}; !slices.Equal(got.Labels, want) {
			t.Errorf("a listing %s keeps the labels %q, want the catalogue's %q", test.status, got.Labels, want)
		}
	}
}
