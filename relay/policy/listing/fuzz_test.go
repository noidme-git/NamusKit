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
	cell, photo, info, price, currency, word, year, players *regexp.Regexp
}

// newDocForms makes the patterns.
func newDocForms() docForms {
	return docForms{
		cell:  regexp.MustCompile(`^[0-9b-hjkmnp-z]{3,6}$`),
		photo: regexp.MustCompile(`^https://blobs\.example\.org/([0-9a-f]{64})(?:\.[0-9a-z]{1,8})?$`),
		info:  regexp.MustCompile(`(?s)^([^ ]+) (.+)$`),
		// A price's, as nip99.Read's doc gives them: an amount, its currency and its frequency.
		price:    regexp.MustCompile(`^(?:0|[1-9][0-9]*)(?:\.[0-9]+)?$`),
		currency: regexp.MustCompile(`^[0-9A-Za-z]{3,8}$`),
		word:     regexp.MustCompile(`^[0-9a-z-]{1,32}$`),
		year:     regexp.MustCompile(`^year:(?:19[0-9]{2}|20[0-2][0-9]|2030)$`),
		players:  regexp.MustCompile(`^players:(?:[1-9]|1[0-2])$`),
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

// docPrice is a listing's price, as nip99.Read's doc says it reads the price and price_max tags.
type docPrice struct {
	isGiven, isRead   bool     // whether the event gives a price, and whether it's one that reads well
	parts             []string // its amount, its currency and perhaps its frequency, as written
	upTo              string   // its upper amount, as written; empty for none, or for one that doesn't read
	isUpTo            bool     // whether the event gives an upper amount beside a price that reads
	lowest, highest   *big.Rat // the ends of what it asks: the same without an upper amount
	isUpToBelowAmount bool
}

// priceOf reads event's price: one price tag, of an amount, a currency and perhaps a frequency; and beside it
// price_max, one amount.
func (f docForms) priceOf(event nostr.Event) docPrice {
	var read docPrice
	var prices [][]string
	for _, tag := range event.Tags {
		if len(tag) > 1 && tag[0] == "price" {
			prices = append(prices, tag[1:])
		}
	}
	isAmount := func(text string) bool { return f.price.MatchString(text) && len(text) <= 32 }
	read.isGiven = len(prices) > 0
	if len(prices) != 1 || len(prices[0]) < 2 || len(prices[0]) > 3 || !isAmount(prices[0][0]) ||
		!f.currency.MatchString(prices[0][1]) || len(prices[0]) == 3 && !f.word.MatchString(prices[0][2]) {
		return read
	}
	read.isRead, read.parts = true, prices[0]
	read.lowest, _ = new(big.Rat).SetString(read.parts[0])
	read.highest = read.lowest
	uppers := event.TagValues("price_max")
	read.isUpTo = len(uppers) > 0
	if len(uppers) != 1 || !isAmount(uppers[0]) {
		return read
	}
	read.upTo = uppers[0]
	upper, _ := new(big.Rat).SetString(read.upTo)
	if read.isUpToBelowAmount = upper.Cmp(read.lowest) < 0; read.isUpToBelowAmount {
		read.lowest = upper
	} else {
		read.highest = upper
	}
	return read
}

// standardFloors are the floors of the kits' standard price bands, as package catalogue's doc lists them, which a
// catalogue that names none has, as shop does: 0, then 1, 2 and 5 times each power of ten from 1 to 10,000,000, then
// 100,000,000.
const standardFloors = "0 1 2 5 10 20 50 100 200 500 1000 2000 5000 10000 20000 50000 100000 200000 500000 1000000 " +
	"2000000 5000000 10000000 20000000 50000000 100000000"

// bandLabels are the labels of the standard bands price reaches, as package catalogue's doc writes them: a band holds
// the prices from its floor up to the next one's, that floor left out, and the last every price from its floor up.
func bandLabels(price docPrice) []string {
	if !price.isRead {
		return nil
	}
	var labels []string
	floors := strings.Fields(standardFloors)
	for index, floor := range floors {
		from, _ := new(big.Rat).SetString(floor)
		isBelow := false // whether the whole band is below the price
		if index+1 < len(floors) {
			next, _ := new(big.Rat).SetString(floors[index+1])
			isBelow = next.Cmp(price.lowest) <= 0
		}
		if !isBelow && from.Cmp(price.highest) <= 0 {
			labels = append(labels, "price:"+price.parts[1]+":"+floor)
		}
	}
	return labels
}

// inShop is what Catalogue's doc and shop's own text say of event: the action, and the field a refusal names, which is
// t for topics that aren't one leaf and its ancestors; then l for a label the leaf doesn't take beside the listing's
// price, one in another namespace, or labels with no L; then spec for a required attribute with no spec that gives it
// a value.
func (f docForms) inShop(event nostr.Event) (policy.Action, string) {
	leaf := leafOf(event, []string{"games", "board-games"}, []string{"games", "card-games"}, []string{"found-items"})
	if leaf == "" {
		return policy.Reject, "t"
	}
	namespaces := event.TagValues("L")
	if slices.ContainsFunc(namespaces, func(name string) bool { return name != "shop" }) {
		return policy.Reject, "l"
	}
	bands := bandLabels(f.priceOf(event))
	labelled := map[string]bool{} // the attributes labelled, and the bands, by their whole labels
	hasPlayers := false
	for _, tag := range event.Tags {
		if len(tag) > 2 && tag[0] == "spec" && tag[1] == "players" {
			hasPlayers = true
		}
		if len(tag) < 2 || tag[0] != "l" {
			continue
		}
		about, _, _ := strings.Cut(tag[1], ":")
		isTaken := leaf != "found-items" && f.year.MatchString(tag[1]) ||
			leaf == "board-games" && tag[1] == "boxed" || leaf == "card-games" && f.players.MatchString(tag[1])
		if slices.Contains(bands, tag[1]) {
			about, isTaken = tag[1], true
		}
		if len(tag) < 3 || tag[2] != "shop" || !isTaken || labelled[about] {
			return policy.Reject, "l"
		}
		labelled[about] = true
	}
	switch {
	case len(labelled) > 0 && len(namespaces) == 0:
		return policy.Reject, "l"
	case leaf == "card-games" && !hasPlayers:
		return policy.Reject, "spec"
	}
	return policy.Accept, ""
}

// inMarket is what Price's doc and market's own text say of event's price: accept for one the listing's category
// takes, or none where it needs none; hold for one with an end outside the band; and reject for any other, with the
// field the refusal names: price, or price_max for an upper amount the rule doesn't take beside a price it does.
func (f docForms) inMarket(event nostr.Event) (policy.Action, string) {
	leaf := leafOf(event, []string{"instruments", "drums"}, []string{"lessons"}, []string{"found-items"})
	price := f.priceOf(event)
	hasTooManyDecimals := func(amount string) bool {
		_, decimals, _ := strings.Cut(amount, ".")
		return len(decimals) > 2
	}
	switch {
	case !price.isGiven && leaf == "drums":
		return policy.Reject, "price"
	case !price.isGiven:
		return policy.Accept, ""
	case leaf == "found-items" || !price.isRead || price.parts[1] != "XYZ" && price.parts[1] != "ABC" ||
		len(price.parts) == 3 && price.parts[2] != "month" || hasTooManyDecimals(price.parts[0]):
		return policy.Reject, "price"
	case price.isUpTo && (price.upTo == "" || price.isUpToBelowAmount || hasTooManyDecimals(price.upTo)):
		return policy.Reject, "price_max"
	}
	least, most := big.NewRat(10, 1), big.NewRat(500050, 100)
	if leaf == "drums" && price.parts[1] == "XYZ" && (price.lowest.Cmp(least) < 0 || price.highest.Cmp(most) > 0) {
		return policy.Hold, ""
	}
	return policy.Accept, ""
}

// FuzzCheck runs the package's rules, as the unit tests make them, on any event a relay may hand them, and holds each
// to its doc, apart from the code (docForms): it has no opinion on an event of another kind, or on a listing the doc
// takes, refuses or holds any other, always the same, and gives a verdict a client reads as it's meant, naming a rule
// of its own and the field at fault; and its work allocates no more than the event's size allows. Its seeds hold every
// event a unit test checks.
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
		shopAction, shopField := forms.inShop(event)
		marketAction, marketField := forms.inMarket(event)
		for _, rule := range []struct {
			id     string
			rule   policy.Rule
			want   policy.Action
			fields []string
		}{
			{"geochain", geoChain(t, true), takes(forms.isOneChain(event, true)), []string{"g"}},
			{"geochain", geoChain(t, false), takes(forms.isOneChain(event, false)), []string{"g"}},
			{"mediaurls", mediaURLs(t), takes(forms.hasOwnPhotos(event)), []string{"image", "imeta"}},
			{"catalogue", shopRule(t), shopAction, []string{shopField}},
			{"price", priceRule(t), marketAction, []string{marketField}},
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
