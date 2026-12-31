package listing_test

import (
	"math/big"
	"regexp"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// docForms are the forms the rules' docs give a listing's values, for the rules as the unit tests make them, as
// patterns written from the docs, apart from the code.
type docForms struct {
	cell, photo, info, price, year, players *regexp.Regexp
}

// newDocForms makes the patterns.
func newDocForms() docForms {
	return docForms{
		cell:    regexp.MustCompile(`^[0-9b-hjkmnp-z]{3,6}$`),
		photo:   regexp.MustCompile(`^https://blobs\.example\.org/([0-9a-f]{64})(?:\.[0-9a-z]{1,8})?$`),
		info:    regexp.MustCompile(`(?s)^([^ ]+) (.+)$`),
		price:   regexp.MustCompile(`^(?:0|[1-9][0-9]*)(?:\.[0-9]+)?$`),
		year:    regexp.MustCompile(`^year:(?:19[0-9]{2}|20[0-2][0-9]|2030)$`),
		players: regexp.MustCompile(`^players:(?:[1-9]|1[0-2])$`),
	}
}

// isOneChain reports whether event's g tags are one place's cells, as GeoChain's doc says for cells of 3 to 6: each
// a cell, at most one of a length, or exactly one when all is true, and each the start of the longest.
func (f docForms) isOneChain(event nostr.Event, all bool) bool {
	cells := event.TagValues("g")
	slices.SortStableFunc(cells, func(a, b string) int { return len(a) - len(b) })
	for index, cell := range cells {
		if !f.cell.MatchString(cell) || index > 0 && len(cells[index-1]) == len(cell) ||
			!strings.HasPrefix(cells[len(cells)-1], cell) {
			return false
		}
	}
	return !all || len(cells) == 4
}

// hasOwnPhotos reports whether event's photos are as MediaURLs' doc says: each address an image tag gives, or an
// imeta's url, thumb, image or fallback, is on the tests' server by its hash, an imeta's x is its url's hash, and
// there are at most three, each url counted once.
func (f docForms) hasOwnPhotos(event nostr.Event) bool {
	urls := map[string]bool{}
	for _, tag := range event.Tags {
		if len(tag) < 2 || tag[0] != "image" && tag[0] != "imeta" {
			continue
		}
		if tag[0] == "image" {
			if !f.photo.MatchString(tag[1]) {
				return false
			}
			urls[tag[1]] = true
			continue
		}
		given := map[string][]string{}
		for _, field := range tag[1:] {
			info := f.info.FindStringSubmatch(field)
			if info == nil {
				return false
			}
			given[info[1]] = append(given[info[1]], info[2])
		}
		if len(given["url"]) != 1 || len(given["x"]) > 1 {
			return false
		}
		for _, address := range slices.Concat(given["url"], given["thumb"], given["image"], given["fallback"]) {
			if !f.photo.MatchString(address) {
				return false
			}
		}
		url := given["url"][0]
		if hashes := given["x"]; len(hashes) == 1 && hashes[0] != f.photo.FindStringSubmatch(url)[1] {
			return false
		}
		urls[url] = true
	}
	return len(urls) <= 3
}

// leafOf is the leaf event's topics name in a catalogue whose leaves have the chains given, as Catalogue's doc says:
// its chain's topics, in any order, each once, and no other; empty for none.
func leafOf(event nostr.Event, chains ...[]string) string {
	topics := slices.Sorted(slices.Values(event.TagValues("t")))
	for _, chain := range chains {
		if slices.Equal(topics, slices.Sorted(slices.Values(chain))) {
			return chain[len(chain)-1]
		}
	}
	return ""
}

// isInShop reports whether event is in one leaf of shop, with the labels the leaf takes, as Catalogue's doc and
// shop's own text say.
func (f docForms) isInShop(event nostr.Event) bool {
	leaf := leafOf(event, []string{"games", "board-games"}, []string{"games", "card-games"}, []string{"found-items"})
	namespaces := event.TagValues("L")
	if leaf == "" || slices.ContainsFunc(namespaces, func(name string) bool { return name != "shop" }) {
		return false
	}
	labelled := map[string]bool{}
	for _, tag := range event.Tags {
		if len(tag) < 2 || tag[0] != "l" {
			continue
		}
		name, _, _ := strings.Cut(tag[1], ":")
		isTaken := leaf != "found-items" && f.year.MatchString(tag[1]) ||
			leaf == "board-games" && tag[1] == "boxed" || leaf == "card-games" && f.players.MatchString(tag[1])
		if len(tag) < 3 || tag[2] != "shop" || !isTaken || labelled[name] {
			return false
		}
		labelled[name] = true
	}
	return (len(labelled) == 0 || len(namespaces) > 0) && (leaf != "card-games" || labelled["players"])
}

// priceInMarket is what Price's doc and market's own text say of event's price: accept for one the listing's category
// takes, or none where it needs none; hold for one outside the band; and reject for any other.
func (f docForms) priceInMarket(event nostr.Event) policy.Action {
	leaf := leafOf(event, []string{"instruments", "drums"}, []string{"lessons"}, []string{"found-items"})
	var price []string
	for _, tag := range event.Tags {
		switch {
		case len(tag) < 2 || tag[0] != "price":
		case price != nil:
			return policy.Reject
		default:
			price = tag[1:]
		}
	}
	switch {
	case price == nil && leaf == "drums":
		return policy.Reject
	case price == nil:
		return policy.Accept
	case leaf == "found-items" || len(price) < 2 || len(price) > 3 || len(price[0]) > 32 ||
		!f.price.MatchString(price[0]) || price[1] != "XYZ" && price[1] != "ABC" ||
		len(price) == 3 && price[2] != "month":
		return policy.Reject
	}
	if _, decimals, _ := strings.Cut(price[0], "."); len(decimals) > 2 {
		return policy.Reject
	}
	amount, _ := new(big.Rat).SetString(price[0])
	least, most := big.NewRat(10, 1), big.NewRat(500050, 100)
	if leaf == "drums" && price[1] == "XYZ" && (amount.Cmp(least) < 0 || amount.Cmp(most) > 0) {
		return policy.Hold
	}
	return policy.Accept
}

// FuzzCheck runs the package's rules, as the unit tests make them, on any event a relay may hand them, and holds each
// to its doc, apart from the code (docForms): it has no opinion on an event of another kind, or on a listing the doc
// takes, refuses or holds any other, always the same, and gives a verdict a client reads as it's meant, naming a rule
// and a field of its own; and its work allocates no more than the event's size allows. Its seeds hold every event a
// unit test checks.
func FuzzCheck(f *testing.F) {
	forms := newDocForms()
	testkit.CheckSeeds(f, f.Name())
	f.Fuzz(func(t *testing.T, raw []byte) {
		event, err := nostr.ParseEvent(raw)
		if err != nil {
			return
		}
		in := policy.Input{Event: event, Raw: raw, Received: now, Now: now}
		takes := func(isTaken bool) policy.Action {
			if isTaken {
				return policy.Accept
			}
			return policy.Reject
		}
		for _, rule := range []struct {
			id     string
			rule   policy.Rule
			want   policy.Action
			fields []string
		}{
			{"geochain", geoChain(t, true), takes(forms.isOneChain(event, true)), []string{"g"}},
			{"geochain", geoChain(t, false), takes(forms.isOneChain(event, false)), []string{"g"}},
			{"mediaurls", mediaURLs(t), takes(forms.hasOwnPhotos(event)), []string{"image", "imeta"}},
			{"catalogue", shopRule(t), takes(forms.isInShop(event)), []string{"t", "l"}},
			{"price", priceRule(t), forms.priceInMarket(event), []string{"price"}},
		} {
			if event.Kind != listingKind {
				rule.want = policy.Accept
			}
			var verdict policy.Verdict
			var has bool
			// Each rule reads the listing once, as FuzzRead of package nip99 bounds, and keeps a word for each tag.
			grown := testkit.Measure(func() { verdict, has = rule.rule.Check(in, nil) }).Bytes
			if grown > uint64(96*len(raw)+64<<10) {
				t.Errorf("%s allocated %d bytes for an event of %d", rule.id, grown, len(raw))
			}
			if again, hasAgain := rule.rule.Check(in, nil); verdict != again || has != hasAgain {
				t.Errorf("%s gave %v (%v), then %v (%v)", rule.id, verdict, has, again, hasAgain)
			}
			if !has {
				if verdict != (policy.Verdict{}) || rule.want != policy.Accept {
					t.Errorf("%s has no opinion, with %v; its doc says %v of %s", rule.id, verdict, rule.want, raw)
				}
				continue
			}
			isItsOwn := verdict == policy.HoldFor(rule.id) ||
				strings.HasPrefix(verdict.Reason.Rule, rule.id+".") && slices.Contains(rule.fields, verdict.Reason.Field)
			if verdict.Action != rule.want || verdict.Validate() != nil || !isItsOwn {
				t.Errorf("%s gave %+v; its doc says %v of %s", rule.id, verdict, rule.want, raw)
			}
		}
	})
}
