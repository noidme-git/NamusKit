package listing_test

import (
	"errors"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/catalogue"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/listing"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// market is a made-up catalogue: instruments, which need a price in a band in XYZ, and drums, which take that from
// them; lessons, whose price is an option; and found items, which take none.
const market = `{
  "v": 1, "version": 1, "namespace": "market",
  "categories": [
    {"id": "instruments", "price": "required", "bands": [{"currency": "XYZ", "min": "10", "max": "5000.50"}]},
    {"id": "drums", "parent": "instruments"},
    {"id": "lessons", "price": "optional"},
    {"id": "found-items", "price": "none"}
  ]
}`

// The words a Price gives when its profile gives none.
const (
	formWords      = "a price isn't an amount, a currency and perhaps a frequency"
	digitsWords    = "a price has more digits than accepted"
	decimalsWords  = "a price has more decimals than accepted"
	currencyWords  = "a price's currency isn't accepted"
	frequencyWords = "a price's frequency isn't accepted"
	noPriceWords   = "a price is required in this category"
	unwantedWords  = "this category takes no price"
	rangeWords     = "a price's upper amount isn't an amount from the price up"
)

// The topics of a listing in each of market's leaves.
var (
	drums      = []string{"t", "instruments", "t", "drums"}
	lessons    = []string{"t", "lessons"}
	foundItems = []string{"t", "found-items"}
)

// marketCatalogue is market, parsed.
func marketCatalogue(t *testing.T) *catalogue.Catalogue {
	t.Helper()
	c, err := catalogue.Parse([]byte(market), 0)
	if err != nil {
		t.Fatalf("the made-up catalogue: %v", err)
	}
	return c
}

// priceRule is a Price over market, for listings priced in XYZ or ABC, once or by the month.
func priceRule(t *testing.T) *listing.Price {
	t.Helper()
	r, err := listing.NewPrice(listing.PriceConfig{Kinds: []nostr.Kind{listingKind}, Catalogue: marketCatalogue(t),
		Currencies: []string{"XYZ", "ABC"}, Frequencies: []string{"month"}})
	if err != nil {
		t.Fatalf("got %v, want a rule", err)
	}
	return r
}

// listed is a listing in the category topics name, flattened as name and value, with tags after them.
func listed(topics []string, tags ...[]string) policy.Input {
	var all [][]string
	for index := 0; index+1 < len(topics); index += 2 {
		all = append(all, []string{topics[index], topics[index+1]})
	}
	return input(listingKind, append(all, tags...)...)
}

// price is a price tag with values.
func price(values ...string) []string {
	return append([]string{"price"}, values...)
}

// upTo is a price_max tag, a price's upper amount, with values.
func upTo(values ...string) []string {
	return append([]string{"price_max"}, values...)
}

func TestPriceTakesAPriceTheCategoryTakes(t *testing.T) {
	r := priceRule(t)
	tests := []struct {
		name string
		in   policy.Input
	}{
		{"within the band", listed(drums, price("120", "XYZ"))},
		{"the band's lowest", listed(drums, price("10", "XYZ"))},
		{"the band's lowest, with decimals", listed(drums, price("10.00", "XYZ"))},
		{"the band's highest", listed(drums, price("5000.50", "XYZ"))},
		{"the band's highest, with one decimal", listed(drums, price("5000.5", "XYZ"))},
		{"two decimals", listed(drums, price("12.99", "XYZ"))},
		{"a currency the category has no band in", listed(drums, price("3", "ABC"))},
		{"a frequency", listed(lessons, price("20", "XYZ", "month"))},
		{"an optional price given", listed(lessons, price("0", "ABC"))},
		{"an optional price left out", listed(lessons)},
		{"a category without a price, and none given", listed(foundItems)},
		{"no category: the catalogue rule's to refuse", listed(nil, price("1", "XYZ"))},
		{"a range within the band", listed(drums, price("120", "XYZ"), upTo("300"))},
		{"a range of one amount, written two ways", listed(drums, price("120", "XYZ"), upTo("120.00"))},
		{"a range to the band's highest", listed(drums, price("10", "XYZ"), upTo("5000.50"))},
		{"a range by the month", listed(lessons, price("20", "XYZ", "month"), upTo("35"))},
		{"an upper amount with no price, which says nothing", listed(lessons, upTo("35"))},
		{"a malformed upper amount with no price, which says nothing", listed(lessons, upTo("3e2"))},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if v, has := check(r, seeded(t, test.in)); has {
				t.Errorf("got %v, want no objection", v)
			}
		})
	}
}

func TestPriceRefusesAPriceTheCategoryOrTheRuleDoesntTake(t *testing.T) {
	r := priceRule(t)
	tests := []struct {
		name string
		in   policy.Input
		want string // the rule, after "price."
	}{
		{"a missing price", listed(drums), "missing"},
		{"a price in a category without a price", listed(foundItems, price("5", "XYZ")), "unwanted"},
		{"three decimals", listed(drums, price("12.999", "XYZ")), "decimals"},
		{"three decimals, the last a zero", listed(drums, price("12.990", "XYZ")), "decimals"},
		{"an exponent", listed(drums, price("1e3", "XYZ")), "form"},
		{"a sign", listed(drums, price("-5", "XYZ")), "form"},
		{"separators", listed(drums, price("1,200", "XYZ")), "form"},
		{"no currency", listed(drums, price("120")), "form"},
		{"two prices", listed(drums, price("120", "XYZ"), price("130", "XYZ")), "form"},
		{"a currency the relay doesn't take", listed(drums, price("120", "QQQ")), "currency"},
		{"a currency in another case", listed(drums, price("120", "xyz")), "currency"},
		{"a frequency the relay doesn't take", listed(lessons, price("20", "XYZ", "week")), "frequency"},
		{"a malformed price where none is taken", listed(foundItems, price("1e3", "XYZ")), "form"},
	}
	words := map[string]string{"missing": noPriceWords, "unwanted": unwantedWords, "decimals": decimalsWords,
		"form": formWords, "currency": currencyWords, "frequency": frequencyWords}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			v, has := check(r, seeded(t, test.in))
			if want := refusal(words[test.want], "price."+test.want, "price"); !has || v != want {
				t.Errorf("got %v (%v), want %v", v, has, want)
			}
		})
	}
}

// A price's upper amount (price_max) is read beside its price, as the kits write a range: one amount, from the price's
// up, within the rule's digits and decimals. Each refusal names price_max, the tag that broke it.
func TestPriceRefusesAnUpperAmountTheRuleDoesntTake(t *testing.T) {
	ten := 10
	r, err := listing.NewPrice(listing.PriceConfig{Kinds: []nostr.Kind{listingKind}, Catalogue: marketCatalogue(t),
		Currencies: []string{"XYZ"}, MaxDigits: &ten})
	if err != nil {
		t.Fatal(err)
	}
	tests := []struct {
		name string
		in   policy.Input
		want string // the rule, after "price."
	}{
		{"below the price", listed(drums, price("120", "XYZ"), upTo("100")), "range"},
		{"below the price by a hundredth", listed(drums, price("120.50", "XYZ"), upTo("120.49")), "range"},
		{"not an amount", listed(drums, price("120", "XYZ"), upTo("1e3")), "range"},
		{"a sign", listed(drums, price("120", "XYZ"), upTo("+300")), "range"},
		{"empty", listed(drums, price("120", "XYZ"), upTo("")), "range"},
		{"given twice", listed(drums, price("120", "XYZ"), upTo("300"), upTo("400")), "range"},
		{"eleven digits", listed(lessons, price("1", "XYZ"), upTo("10000000000")), "digits"},
		{"three decimals", listed(lessons, price("1", "XYZ"), upTo("12.999")), "decimals"},
	}
	words := map[string]string{"range": rangeWords, "digits": digitsWords, "decimals": decimalsWords}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			v, has := check(r, seeded(t, test.in))
			if want := refusal(words[test.want], "price."+test.want, "price_max"); !has || v != want {
				t.Errorf("got %v (%v), want %v", v, has, want)
			}
		})
	}
}

// The price itself is checked first: a range whose price breaks the rule is refused at price.
func TestPriceRefusesAPriceBeforeItsUpperAmount(t *testing.T) {
	v, has := check(priceRule(t), seeded(t, listed(drums, price("12.999", "XYZ"), upTo("1e3"))))
	if want := refusal(decimalsWords, "price.decimals", "price"); !has || v != want {
		t.Errorf("got %v (%v), want %v", v, has, want)
	}
}

func TestPriceHoldsAPriceOutsideItsBandAndNeverRefusesIt(t *testing.T) {
	r := priceRule(t)
	tests := []struct {
		name string
		in   policy.Input
	}{
		{"just below the band", listed(drums, price("9.99", "XYZ"))},
		{"nothing", listed(drums, price("0", "XYZ"))},
		{"just above the band", listed(drums, price("5000.51", "XYZ"))},
		{"far above the band", listed(drums, price("99999999", "XYZ"))},
		{"a range up past the band", listed(drums, price("120", "XYZ"), upTo("5000.51"))},
		{"a range from below the band", listed(drums, price("5", "XYZ"), upTo("300"))},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			v, has := check(r, seeded(t, test.in))
			if want := policy.HoldFor("price"); !has || v != want {
				t.Errorf("got %v (%v), want %v", v, has, want)
			}
			if err := v.Validate(); err != nil {
				t.Errorf("got %v, a verdict a client misreads", err)
			}
		})
	}
}

func TestPriceTakesAtMostMaxDigitsBeforeThePoint(t *testing.T) {
	ten := 10 // a page's cap beside the rule's own 2 decimals: up to 9999999999.99
	r, err := listing.NewPrice(listing.PriceConfig{Kinds: []nostr.Kind{listingKind}, Catalogue: marketCatalogue(t),
		Currencies: []string{"XYZ"}, MaxDigits: &ten})
	if err != nil {
		t.Fatal(err)
	}
	tests := []struct {
		name string
		in   policy.Input
		want string // the refusal's rule, after "price."; empty for no objection
	}{
		{"ten digits", listed(lessons, price("9999999999", "XYZ")), ""},
		{"ten digits and two decimals", listed(lessons, price("9999999999.99", "XYZ")), ""},
		{"one digit", listed(lessons, price("0.5", "XYZ")), ""},
		{"eleven digits", listed(lessons, price("10000000000", "XYZ")), "digits"},
		{"eleven digits, where a band would hold it", listed(drums, price("10000000000", "XYZ")), "digits"},
		{"two decimals, the rule's own", listed(lessons, price("12.99", "XYZ")), ""},
		{"three decimals", listed(lessons, price("12.999", "XYZ")), "decimals"},
	}
	words := map[string]string{"digits": digitsWords, "decimals": decimalsWords}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			v, has := check(r, seeded(t, test.in))
			switch {
			case test.want == "" && has:
				t.Errorf("got %v, want no objection", v)
			case test.want != "" && v != refusal(words[test.want], "price."+test.want, "price"):
				t.Errorf("got %v (%v), want a refusal by price.%s", v, has, test.want)
			}
		})
	}
}

func TestPriceTakesTheDecimalsItsConfigurationGives(t *testing.T) {
	none, three := 0, 3
	tests := []struct {
		name        string
		maxDecimals *int
		amount      string
		refused     bool
	}{
		{"whole amounts only: a whole amount", &none, "120", false},
		{"whole amounts only: one decimal", &none, "120.5", true},
		{"three decimals: three", &three, "12.999", false},
		{"three decimals: four", &three, "12.9999", true},
		{"three decimals: four, the last a zero", &three, "12.9990", true},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			r, err := listing.NewPrice(listing.PriceConfig{Kinds: []nostr.Kind{listingKind},
				Catalogue: marketCatalogue(t), Currencies: []string{"XYZ"}, MaxDecimals: test.maxDecimals})
			if err != nil {
				t.Fatal(err)
			}
			v, has := check(r, seeded(t, listed(lessons, price(test.amount, "XYZ"))))
			if want := refusal(decimalsWords, "price.decimals", "price"); test.refused && v != want {
				t.Errorf("got %v (%v), want %v", v, has, want)
			} else if !test.refused && has {
				t.Errorf("got %v, want no objection", v)
			}
		})
	}
}

func TestPriceTakesNoFrequencyWhenItsConfigurationGivesNone(t *testing.T) {
	r, err := listing.NewPrice(listing.PriceConfig{Kinds: []nostr.Kind{listingKind}, Catalogue: marketCatalogue(t),
		Currencies: []string{"XYZ"}})
	if err != nil {
		t.Fatal(err)
	}
	if v, _ := check(r, seeded(t, listed(lessons, price("20", "XYZ", "month")))); v.Reason.Rule != "price.frequency" {
		t.Errorf("a frequency, with none configured: got %v, want price.frequency", v)
	}
}

func TestPriceReadsOnlyItsKinds(t *testing.T) {
	if v, has := check(priceRule(t), seeded(t, input(30403, drums[:2], price("1e3", "QQQ")))); has {
		t.Errorf("got %v, want no opinion on a kind the rule doesn't read", v)
	}
}

func TestPriceAnswersInItsOwnWordsAndID(t *testing.T) {
	r, err := listing.NewPrice(listing.PriceConfig{ID: "asking", Kinds: []nostr.Kind{listingKind},
		Catalogue: marketCatalogue(t), Currencies: []string{"XYZ"}, Outside: "hold",
		Words: listing.PriceWords{Missing: "add a price"}})
	if err != nil {
		t.Fatal(err)
	}
	if r.ID() != "asking" {
		t.Errorf("got ID %q, want asking", r.ID())
	}
	v, _ := check(r, seeded(t, listed(drums)))
	if want := refusal("add a price", "asking.missing", "price"); v != want {
		t.Errorf("got %v, want %v", v, want)
	}
	if v, _ := check(r, seeded(t, listed(drums, price("1", "XYZ")))); v != policy.HoldFor("asking") {
		t.Errorf("got %v, want a hold in the rule's ID", v)
	}
}

func TestNewPriceRefusesWhatItCantRun(t *testing.T) {
	none, below := 0, -1
	want := strict.Errors{
		{Path: "$.kinds", Problem: listing.NoKinds},
		{Path: "$", Problem: listing.NoCatalogue},
		{Path: "$.currencies", Problem: listing.NoCurrencies},
		{Path: "$.frequencies[1]", Problem: listing.BadFrequency},
		{Path: "$.maxDigits", Problem: listing.BadMaxDigits},
		{Path: "$.maxDecimals", Problem: listing.BadMaxDecimals},
		{Path: "$.outside", Problem: listing.BadOutside},
	}
	_, err := listing.NewPrice(listing.PriceConfig{Frequencies: []string{"month", "Month"}, MaxDigits: &none,
		MaxDecimals: &below, Outside: "flag"})
	if got, _ := errors.AsType[strict.Errors](err); !slices.Equal(got, want) {
		t.Errorf("got %v, want %v", err, want)
	}
	want = strict.Errors{{Path: "$.currencies[0]", Problem: listing.BadCurrency}}
	_, err = listing.NewPrice(listing.PriceConfig{Kinds: []nostr.Kind{listingKind}, Catalogue: marketCatalogue(t),
		Currencies: []string{"X", "XYZ"}})
	if got, _ := errors.AsType[strict.Errors](err); !slices.Equal(got, want) {
		t.Errorf("got %v, want %v", err, want)
	}
}
