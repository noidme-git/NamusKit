package main

import (
	"maps"
	"os"
	"reflect"
	"slices"
	"strings"
	"testing"
	"testing/fstest"
	"time"

	"github.com/noidme-git/NamusKit/relay/catalogue"
	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/gate/budget"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/search/doc"
	"github.com/noidme-git/NamusKit/relay/search/index"
	"github.com/noidme-git/NamusKit/relay/search/rank"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// listingsTemplate is the kit's search profile for a marketplace's listings.
const listingsTemplate = "../../templates/search/listings.json"

func TestTheListingsTemplate(t *testing.T) {
	data, err := os.ReadFile(listingsTemplate)
	if err != nil {
		t.Fatal(err)
	}
	var got profileFile
	if err := strict.DecodeFile(data, &got, config.RefuseInlineKeys()); err != nil {
		t.Fatalf("the template isn't read strictly: %v", err)
	}
	var file config.Ref
	if err := file.UnmarshalText([]byte("@catalogue.json")); err != nil {
		t.Fatal(err)
	}
	want := profileFile{
		V:         1,
		Catalogue: file,
		Doc:       doc.Spec{Kinds: []nostr.Kind{30402}, Hide: []string{"sold"}},
		Rank: rank.Params{
			Weights: map[doc.Field]float64{doc.Title: 3, doc.Summary: 2, doc.Content: 1, doc.Location: 1,
				doc.Attributes: 1},
			K1:       1.2,
			B:        0.75,
			HalfLife: config.Duration(14 * 24 * time.Hour),
			Orders:   []rank.Order{rank.Relevance, rank.Newest, rank.PriceAscending, rank.PriceDescending, rank.Nearest},
		},
		Index: index.Limits{Docs: 100000, Tombstones: 100000, Postings: 100000},
		Budget: budget.Limits{ConnectionsPerNetwork: 30, ConnectionsPerSite: 120, FiltersPerRequest: 10,
			ValuesPerFilter: 64, MaxLimit: 100, ReadsPerNetwork: budget.Rate{Count: 60, Per: 20 * time.Second},
			ReadsPerSite: budget.Rate{Count: 240, Per: 20 * time.Second}},
		MaxMessage: 65536,
	}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("the template reads as\n%+v\nwant\n%+v", got, want)
	}
}

func TestTheListingsTemplateHidesSoldListingsAndKeepsItsCataloguesLabels(t *testing.T) {
	data, err := os.ReadFile(listingsTemplate)
	if err != nil {
		t.Fatal(err)
	}
	files := fstest.MapFS{"listings.json": {Data: data}, "catalogue.json": {Data: readTestdata(t, "catalogue.json")}}
	o := opener{files: files, scope: config.Scope{Profile: "listings.json"}, about: about,
		now: testkit.NewManualClock(start).Now}
	g, err := o.load(data)
	if err != nil {
		t.Fatalf("the template doesn't serve: %v", err)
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
		got, err := g.builder.Doc(event)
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

func TestAProfileIsReadStrictly(t *testing.T) {
	key := strings.Repeat("5a", 32)
	tests := []struct {
		name string
		edit func(profile map[string]any)
		want strict.Errors
	}{
		{"a key the format doesn't have", func(profile map[string]any) { profile["sets"] = map[string]any{} },
			strict.Errors{{Path: "$.sets", Problem: strict.UnknownKey}}},
		{"a key written in a profile", func(profile map[string]any) {
			profile["words"] = map[string]any{"search.read-only": key}
		}, strict.Errors{{Path: `$.words["search.read-only"]`, Problem: config.InlineKey}}},
		{"words for a refusal the relay doesn't give", func(profile map[string]any) {
			profile["words"] = map[string]any{"search.everything": "refused"}
		}, strict.Errors{{Path: `$.words["search.everything"]`, Problem: unknownRefusal}}},
		{"words for a refusal of writes, which the relay's budget never gives", func(profile map[string]any) {
			profile["words"] = map[string]any{"budget.wraps": "too many gift wraps"}
		}, strict.Errors{{Path: `$.words["budget.wraps"]`, Problem: unknownRefusal}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			profile := testProfile(t)
			test.edit(profile)
			_, err := newTestOpener(testFiles(t), testkit.NewManualClock(start)).load(profileText(t, profile))
			if got, isErrors := err.(strict.Errors); !isErrors || !slices.Equal(got, test.want) {
				t.Errorf("got %v, want %v", err, test.want)
			}
		})
	}
}

func TestAProfileIsRefusedWhereItBreaksARule(t *testing.T) {
	tests := []struct {
		name  string
		edit  func(profile map[string]any)
		files fstest.MapFS
		want  strict.Errors
	}{
		{"another version", func(profile map[string]any) { profile["v"] = 2 }, nil,
			strict.Errors{{Path: "$.v", Problem: unknownVersion}}},
		{"no catalogue", func(profile map[string]any) { delete(profile, "catalogue") }, nil,
			strict.Errors{{Path: "$.catalogue", Problem: missing}}},
		{"a catalogue that isn't there", func(profile map[string]any) { profile["catalogue"] = "@other.json" }, nil,
			strict.Errors{{Path: "$.catalogue", Problem: unknownReference}}},
		{"a catalogue the catalogue's reader refuses", nil, fstest.MapFS{
			"catalogue.json": {Data: []byte(`{"v": 1, "version": 1, "namespace": "shop", "categories": []}`)},
		}, strict.Errors{{Path: "$.catalogue.categories", Problem: catalogue.NoCategories}}},
		{"a kind no listing is of", func(profile map[string]any) {
			profile["doc"] = map[string]any{"kinds": []int{1}}
		}, nil, strict.Errors{{Path: "$.doc.kinds[0]", Problem: doc.NotAddressable}}},
		{"a ranking that doesn't run", func(profile map[string]any) {
			profile["rank"].(map[string]any)["k1"] = 0
		}, nil, strict.Errors{{Path: "$.rank.k1", Problem: rank.BadK1}}},
		{"no index limits", func(profile map[string]any) { delete(profile, "index") }, nil,
			strict.Errors{{Path: "$.index", Problem: badIndexLimits}}},
		{"query limits no query keeps", func(profile map[string]any) {
			profile["query"] = map[string]any{"words": -1}
		}, nil, strict.Errors{{Path: "$.query", Problem: badQueryLimits}}},
		{"a budget below zero", func(profile map[string]any) {
			profile["budget"].(map[string]any)["connectionsPerNetwork"] = -1
		}, nil, strict.Errors{{Path: "$.budget.connectionsPerNetwork", Problem: budget.BelowZero}}},
		{"no most filters one request holds", func(profile map[string]any) {
			delete(profile["budget"].(map[string]any), "filtersPerRequest")
		}, nil, strict.Errors{{Path: "$.budget.filtersPerRequest", Problem: noFiltersPerRequest}}},
		{"no most each filter is served", func(profile map[string]any) {
			delete(profile["budget"].(map[string]any), "maxLimit")
		}, nil, strict.Errors{{Path: "$.budget.maxLimit", Problem: noMaxLimit}}},
		{"a budget for writes", func(profile map[string]any) {
			maps.Copy(profile["budget"].(map[string]any), map[string]any{"wraps": map[string]any{
				"kinds": []int{1059}, "perLogin": map[string]any{"count": 30, "per": "1h"}},
				"newKeysPerNetwork": map[string]any{"count": 20, "per": "1d"}})
		}, nil, strict.Errors{{Path: "$.budget.wraps", Problem: writeBudget},
			{Path: "$.budget.newKeysPerNetwork", Problem: writeBudget}}},
		{"no message limit", func(profile map[string]any) { delete(profile, "maxMessage") }, nil,
			strict.Errors{{Path: "$.maxMessage", Problem: missing}}},
		{"words on two lines", func(profile map[string]any) {
			profile["words"] = map[string]any{"search.read-only": "this relay\nis read-only"}
		}, nil, strict.Errors{{Path: `$.words["search.read-only"]`, Problem: badWords}}},
		{"words that end as a rule's brackets do", func(profile map[string]any) {
			profile["words"] = map[string]any{"search.cost": "too costly [search.words]"}
		}, nil, strict.Errors{{Path: `$.words["search.cost"]`, Problem: badWords}}},
		{"a budget's words on two lines", func(profile map[string]any) {
			profile["words"] = map[string]any{"budget.reads": "slow\ndown"}
		}, nil, strict.Errors{{Path: `$.words["budget.reads"]`, Problem: badWords}}},
		{"every fault at once", func(profile map[string]any) {
			profile["v"] = 2
			delete(profile, "maxMessage")
		}, nil, strict.Errors{{Path: "$.v", Problem: unknownVersion}, {Path: "$.maxMessage", Problem: missing}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			profile := testProfile(t)
			if test.edit != nil {
				test.edit(profile)
			}
			files := testFiles(t)
			for name, file := range test.files {
				files[name] = file
			}
			_, err := newTestOpener(files, testkit.NewManualClock(start)).load(profileText(t, profile))
			if got, isErrors := err.(strict.Errors); !isErrors || !slices.Equal(got, test.want) {
				t.Errorf("got %v, want %v", err, test.want)
			}
		})
	}
}

func TestAProfileWordsTheRefusalsItNames(t *testing.T) {
	paced := budget.Decision{Refusal: budget.ReadsTooFast, Retry: 10 * time.Second}
	tests := []struct {
		name       string
		reasons    map[string]any
		want       nostr.Reason
		wantBudget nostr.Reason // the words for paced
	}{
		{"by default, naming its rule", nil,
			nostr.Reason{Code: nostr.CodeBlocked, Words: "searches only", Rule: string(readOnly)},
			nostr.Reason{Code: nostr.CodeRateLimited, Words: "slow down", Rule: string(budget.ReadsTooFast),
				Retry: 10 * time.Second}},
		{"as a relay wrote them before it named its rules", map[string]any{"ruleRefs": false},
			nostr.Reason{Code: nostr.CodeBlocked, Words: "searches only"},
			nostr.Reason{Code: nostr.CodeRateLimited, Words: "slow down"}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			profile := testProfile(t)
			profile["words"] = map[string]any{string(readOnly): "searches only",
				string(budget.ReadsTooFast): "slow down"}
			if test.reasons != nil {
				profile["reasons"] = test.reasons
			}
			g, err := newTestOpener(testFiles(t), testkit.NewManualClock(start)).load(profileText(t, profile))
			if err != nil {
				t.Fatal(err)
			}
			if got := g.reasons.reason(readOnly, ""); got != test.want {
				t.Errorf("got %+v, want %+v", got, test.want)
			}
			if got := g.reasons.budget(paced); got != test.wantBudget {
				t.Errorf("the budget's: got %+v, want %+v", got, test.wantBudget)
			}
			if got, want := g.reasons.reason(unreadable, ""), "a message this relay can't read"; got.Words != want {
				t.Errorf("a refusal the profile doesn't word reads %q, want the relay's own %q", got.Words, want)
			}
			unworded := budget.Decision{Refusal: budget.TooManyFilters}
			if got, want := g.reasons.budget(unworded), "too many filters in one request"; got.Words != want {
				t.Errorf("a refusal of the budget's the profile doesn't word reads %q, want the budget's own %q",
					got.Words, want)
			}
		})
	}
}
