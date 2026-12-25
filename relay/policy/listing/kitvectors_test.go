package listing_test

import (
	"encoding/json"
	"slices"
	"testing"
	"testing/fstest"
	"time"

	"github.com/noidme-git/NamusKit/relay/catalogue"
	"github.com/noidme-git/NamusKit/relay/geohash"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/chain"
	"github.com/noidme-git/NamusKit/relay/policy/listing"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
	"github.com/noidme-git/NamusKit/relay/policy/shape"
	"github.com/noidme-git/NamusKit/relay/vectors"
)

// kitCatalogue is the catalogue of the marketplace the kit's listing events are sent in: bicycles, under vehicles,
// filed by category and place alone, with no price bands and no labels, in the kit's label namespace.
const kitCatalogue = `{"v": 1, "version": 1, "namespace": "ugc",
  "categories": [{"id": "vehicles"}, {"id": "bicycles", "parent": "vehicles"}]}`

// kitMarketplace is a relay's write policy for that marketplace, as the relay's design and the kit's contract with a
// marketplace's relay give it. It takes deletions and listings; a listing names its key in a d that keeps its
// address within 128 bytes, its title, when it was published and its status, active or sold; it expires from a day to
// thirty days after it comes; a deletion names the kinds it deletes, listings alone, and by address only its author's;
// a listing is filed in one chain of cells from length 3 to 6, with photos on the marketplace's photo host by their
// hashes, in one leaf of the catalogue in force, at a price, when it gives one, in a currency the kit's listings use
// and at any period the kit offers. As every profile, it names no catalogue of its own: the program gives its rules
// the one in force.
const kitMarketplace = `{
  "v": 1,
  "reasons": {"ruleRefs": true},
  "rules": [
    {"rule": "kinds", "options": {"accept": [5, 30402]}},
    {"rule": "tags", "options": {"shapes": [{"kinds": [30402], "tags": [
      {"name": "d", "required": true, "max": 1, "value": {"re": "[A-Za-z0-9_-]{1,57}"}},
      {"name": "title", "required": true, "max": 1},
      {"name": "published_at", "required": true, "max": 1, "value": {"int": [0, 9007199254740991]}},
      {"name": "status", "required": true, "max": 1, "value": {"enum": ["active", "sold"]}}
    ]}]}},
    {"rule": "expiry", "options": {"windows": [{"kinds": [30402], "required": true, "min": "1d", "max": "30d"}]}},
    {"rule": "deletion", "options": {"targets": [30402], "requireK": true, "ownOnly": true}},
    {"rule": "geochain", "options": {"kinds": [30402], "lengths": [3, 6], "all": true}},
    {"rule": "mediaurls", "options": {"kinds": [30402], "prefixes": ["https://media.example.com/"], "max": 12,
     "hashInPath": true}},
    {"rule": "catalogue", "options": {"kinds": [30402]}},
    {"rule": "price", "options": {"kinds": [30402], "currencies": ["EUR", "INR"],
     "frequencies": ["hour", "day", "week", "month", "year"]}}
  ]
}`

// kitRefusals are the refusals the marketplace's policy gives the events the kit refuses to read, each a listing's
// event with one thing changed, as its case's name says: a kind the marketplace doesn't take is blocked by the kinds
// rule; a listing with no key misses the d its tags require; cells that are missing, or aren't one place's chain,
// break GeoChain at g; and a category the catalogue doesn't have breaks Catalogue at t. A refusal's field is the part
// of the listing's form the kit points at.
var kitRefusals = map[string]nostr.Reason{
	"invalid-no-key":                        {Code: nostr.CodeInvalid, Rule: "tags.missing", Field: "d"},
	"invalid-inactive-kind":                 {Code: nostr.CodeBlocked, Rule: "kinds"},
	"invalid-no-cells":                      {Code: nostr.CodeInvalid, Rule: "geochain.missing", Field: "g"},
	"invalid-cells-not-one-chain":           {Code: nostr.CodeInvalid, Rule: "geochain.chain", Field: "g"},
	"invalid-two-cells-of-one-length":       {Code: nostr.CodeInvalid, Rule: "geochain.chain", Field: "g"},
	"invalid-category-not-in-the-catalogue": {Code: nostr.CodeInvalid, Rule: "catalogue.category", Field: "t"},
}

// kitEventInput is an event a marketplace's relay receives from the kit: unsigned, with its ID.
type kitEventInput struct {
	Event json.RawMessage `json:"event"`
}

// kitEventExpect is what the kit reads an event as: a listing, the addresses a deletion takes down, or a refusal.
type kitEventExpect struct {
	Listing *kitListingCategory `json:"listing"`
	Deletes []string            `json:"deletes"`
	Refused bool                `json:"refused"`
}

// kitListingCategory is a listing as the kit reads it, of which the rules' test reads its category: relay/nip99's
// test reads its fields, and relay/search/doc's its state and expiry.
type kitListingCategory struct {
	Address    json.RawMessage `json:"address"`
	Category   string          `json:"category"`
	State      json.RawMessage `json:"state"`
	Title      json.RawMessage `json:"title"`
	Price      json.RawMessage `json:"price"`
	Photos     json.RawMessage `json:"photos"`
	Cells      json.RawMessage `json:"cells"`
	Topics     json.RawMessage `json:"topics"`
	Expiration json.RawMessage `json:"expiration"`
}

// The marketplace's policy takes every event the kit sends, each listing in the category the kit reads, each
// deletion naming the addresses the kit says it takes down; and refuses each event the kit refuses to read, with the
// rule and the field the design gives its fault. Each event comes as the kit sends it, decided at its own date. The kit
// has written the area, so a run without it fails.
func TestListingEventsVectors(t *testing.T) {
	market, err := catalogue.Parse([]byte(kitCatalogue), 0)
	if err != nil {
		t.Fatalf("the kit's catalogue: %v", err)
	}
	c := kitPolicy(t, market)
	vectors.Require(t, "listing-events").Run(t, func(t *testing.T, vc vectors.Case) {
		var input kitEventInput
		var expect kitEventExpect
		vc.Decode(t, &input, &expect)
		event, err := nostr.ParseRumor(input.Event)
		if err != nil {
			t.Fatalf("its event doesn't read as an unsigned event with its own ID: %v", err)
		}
		at := time.Unix(event.CreatedAt, 0)
		got := c.Decide(policy.Input{Event: event, Raw: event.MarshalRumor(), Received: at, Now: at},
			&policytest.Facts{}).Verdict
		switch {
		case expect.Listing != nil && expect.Deletes == nil && !expect.Refused:
			if got.Action != policy.Accept {
				t.Fatalf("the policy answered %q; want the listing accepted", got)
			}
			if leaf, isLeaf := market.Leaf(event.TagValues("t")); !isLeaf || leaf.ID != expect.Listing.Category {
				t.Fatalf("the catalogue reads the topics %q as %q, %v; want %q", event.TagValues("t"), leaf.ID,
					isLeaf, expect.Listing.Category)
			}
		case expect.Listing == nil && expect.Deletes != nil && !expect.Refused:
			if got.Action != policy.Accept {
				t.Fatalf("the policy answered %q; want the deletion accepted", got)
			}
			checkDeletes(t, event, expect.Deletes)
		case expect.Listing == nil && expect.Deletes == nil && expect.Refused:
			want, found := kitRefusals[vc.Name]
			if !found {
				t.Fatalf("the kit refuses this case, and kitRefusals doesn't say how the policy refuses it; the "+
					"policy answered %q", got)
			}
			reason := got.Reason
			if got.Action != policy.Reject || reason.Code != want.Code || reason.Rule != want.Rule ||
				reason.Field != want.Field {
				t.Fatalf("the policy answered %q; want a refusal %s [%s@%s]", got, want.Code, want.Rule, want.Field)
			}
		default:
			t.Fatal("its expect gives none or more than one of a listing, a deletion's addresses and a refusal")
		}
	})
}

// kitPolicy builds the kit's marketplace's policy, kitMarketplace with inForce the catalogue its rules read, as the
// program gives them the one it has in force, failing t when it can't.
func kitPolicy(t *testing.T, inForce *catalogue.Catalogue) *chain.Chain {
	t.Helper()
	fsys := fstest.MapFS{"marketplace.json": {Data: []byte(kitMarketplace)}}
	loaded, err := profile.Load(fsys, "marketplace.json")
	if err != nil {
		t.Fatalf("the marketplace's profile: %v", err)
	}
	var rules profile.Registry
	shape.Register(&rules)
	listing.Register(&rules, inForce)
	c, err := profile.Build(loaded, profile.Deps{Rules: &rules})
	if err != nil {
		t.Fatalf("the marketplace's profile didn't build: %v", err)
	}
	return c
}

// checkDeletes checks that a deletion's a tags, read as addresses, are the addresses the kit says it takes down.
func checkDeletes(t *testing.T, event nostr.Event, want []string) {
	t.Helper()
	var got []string
	for _, value := range event.TagValues("a") {
		address, err := nostr.ParseAddress(value)
		if err != nil {
			t.Fatalf("the deletion's a tag %q: %v", value, err)
		}
		got = append(got, address.String())
	}
	slices.Sort(got)
	if !slices.Equal(got, want) {
		t.Fatalf("the deletion takes down %q; the kit says %q", got, want)
	}
}

// areaPostKind is the kind of the area posts the kit's area tags are written on, a kind whose codec writes no tags
// of its own. GeoChain reads the cells alone, whatever the kind.
const areaPostKind nostr.Kind = 1

// areaTagsInput is a post the kit writes area tags for: its cell, the shortest and longest lengths of its chain, its
// topics, its labels and their namespace, and its key and expiry when it has them.
type areaTagsInput struct {
	Operation  string          `json:"operation"`
	Cell       string          `json:"cell"`
	Shortest   int             `json:"shortest"`
	Longest    int             `json:"longest"`
	Topics     json.RawMessage `json:"topics"`
	Labels     json.RawMessage `json:"labels"`
	Namespace  json.RawMessage `json:"namespace"`
	Key        json.RawMessage `json:"key"`
	Expiration json.RawMessage `json:"expiration"`
}

// areaTagsExpect is the post's tags, in the kit's order.
type areaTagsExpect struct {
	Tags [][]string `json:"tags"`
}

// casesOf are the cases of the kit's area whose input's operation is operation. others are the area's other
// operations, which its other tests read: a case of an operation none of these names fails t, naming the case, so a
// case no test reads can't pass unseen. An area with no case of operation fails t too.
func casesOf(t *testing.T, area, operation string, others ...string) vectors.Area {
	t.Helper()
	read := vectors.Require(t, area)
	operations := append([]string{operation}, others...)
	var found []vectors.Case
	for _, c := range read.Cases {
		var input struct {
			Operation string `json:"operation"`
		}
		if err := json.Unmarshal(c.Input, &input); err != nil {
			t.Fatalf("case %q: its operation: %v", c.Name, err)
		}
		if !slices.Contains(operations, input.Operation) {
			t.Fatalf("case %q: its operation %q is none of the %s area's, %q, so no test reads it", c.Name,
				input.Operation, area, operations)
		}
		if input.Operation == operation {
			found = append(found, c)
		}
	}
	if len(found) == 0 {
		t.Fatalf("the %s area has no %s cases", area, operation)
	}
	read.Cases = found
	return read
}

// areaChain is a GeoChain over cells of shortest to longest, requiring all of them, failing t when it can't make it.
func areaChain(t *testing.T, shortest, longest int) *listing.GeoChain {
	t.Helper()
	r, err := listing.NewGeoChain(listing.GeoChainConfig{Kinds: []nostr.Kind{areaPostKind},
		Lengths: [2]int{shortest, longest}, All: true})
	if err != nil {
		t.Fatalf("NewGeoChain over %d to %d: %v", shortest, longest, err)
	}
	return r
}

// GeoChain takes every chain of cells the kit writes on a post, at the lengths the kit writes it at, each required;
// and the lengths agree to the one at both ends: a rule that takes one length fewer refuses the chain's cell at that
// end, and one that requires one length more finds a cell missing, wherever such a rule's lengths are a cell's. The
// kit has written the area, so a run without it fails. The area's filters cases are the read budget's to check
// (relay/gate/budget); a case of any other operation fails the test, as no test would read it.
func TestAreaTagsVectors(t *testing.T) {
	casesOf(t, "area-tags", "tags", "filters").Run(t, func(t *testing.T, c vectors.Case) {
		var input areaTagsInput
		var expect areaTagsExpect
		c.Decode(t, &input, &expect)
		post := seller.Input(nostr.Event{CreatedAt: now.Unix(), Kind: areaPostKind, Tags: expect.Tags}, now)
		if v, has := check(areaChain(t, input.Shortest, input.Longest), post); has {
			t.Fatalf("GeoChain over %d to %d answered %v; want the chain taken", input.Shortest, input.Longest, v)
		}
		outside := refusal(cellWords, "geochain.cell", "g")
		missing := refusal(missingWords, "geochain.missing", "g")
		neighbours := []struct {
			shortest, longest int
			want              policy.Verdict
		}{
			{input.Shortest + 1, input.Longest, outside},
			{input.Shortest, input.Longest - 1, outside},
			{input.Shortest - 1, input.Longest, missing},
			{input.Shortest, input.Longest + 1, missing},
		}
		for _, n := range neighbours {
			if n.shortest < 1 || n.shortest > n.longest || n.longest > geohash.MaxLength {
				continue
			}
			if v, has := check(areaChain(t, n.shortest, n.longest), post); !has || v != n.want {
				t.Fatalf("GeoChain over %d to %d answered %v, %v; want %v", n.shortest, n.longest, v, has, n.want)
			}
		}
	})
}
