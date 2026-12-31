package catalogue_test

import (
	"errors"
	"os"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/catalogue"
	"github.com/noidme-git/NamusKit/relay/nip99"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// fixture is the made-up catalogue in testdata: tools, with saws and their hand saws, and drills; and found items,
// which take no price. It's at version 3, and its price bands start at 0, 100, 500 and 1000.
func fixture(t *testing.T) []byte {
	t.Helper()
	data, err := os.ReadFile("testdata/catalogue.json")
	if err != nil {
		t.Fatal(err)
	}
	return data
}

// parsed is the fixture, parsed.
func parsed(t *testing.T) *catalogue.Catalogue {
	t.Helper()
	c, err := catalogue.Parse(fixture(t), 0)
	if err != nil {
		t.Fatalf("the fixture: %v", err)
	}
	return c
}

func TestParseRefusesAStaleVersion(t *testing.T) {
	if _, err := catalogue.Parse(fixture(t), 3); err != nil {
		t.Errorf("at its own version: got %v, want the catalogue", err)
	}
	_, err := catalogue.Parse(fixture(t), 4)
	if want := (strict.Errors{{Path: "$.version", Problem: catalogue.Stale}}); !equalErrors(err, want) {
		t.Errorf("below the version in force: got %v, want %v", err, want)
	}
}

func TestParseGivesTheVersionAndNamespace(t *testing.T) {
	c := parsed(t)
	if c.Version() != 3 || c.Namespace() != "shop" {
		t.Errorf("got version %d and namespace %q, want 3 and shop", c.Version(), c.Namespace())
	}
}

func TestCategoryAnswersLeafAncestorsAndFlags(t *testing.T) {
	c := parsed(t)
	tests := []struct {
		id           string
		chain        []string
		isLeaf       bool
		price        catalogue.PriceNeed
		flags, legal []string
	}{
		{"tools", []string{"tools"}, false, catalogue.PriceRequired, []string{"sharp"}, []string{"tool-safety"}},
		{"saws", []string{"tools", "saws"}, false, catalogue.PriceRequired, []string{"sharp", "blade"},
			[]string{"tool-safety"}},
		{"hand-saws", []string{"tools", "saws", "hand-saws"}, true, catalogue.PriceRequired,
			[]string{"sharp", "blade"}, []string{"tool-safety"}},
		{"drills", []string{"tools", "drills"}, true, catalogue.PriceRequired, []string{"sharp"},
			[]string{"tool-safety"}},
		{"found-items", []string{"found-items"}, true, catalogue.PriceNone, nil, nil},
	}
	for _, test := range tests {
		got, found := c.Category(test.id)
		if !found {
			t.Errorf("%s: not found", test.id)
			continue
		}
		if got.ID != test.id || !slices.Equal(got.Chain, test.chain) || got.IsLeaf != test.isLeaf ||
			got.Price != test.price || !slices.Equal(got.Flags, test.flags) || !slices.Equal(got.Legal, test.legal) {
			t.Errorf("%s: got %+v", test.id, got)
		}
	}
	if _, found := c.Category("ladders"); found {
		t.Error("a category the catalogue doesn't have: found")
	}
}

func TestCategoryGivesTheNearestBand(t *testing.T) {
	c := parsed(t)
	tests := []struct {
		id, currency string
		found        bool
		min, max     string
	}{
		{"drills", "XYZ", true, "10", "50000"},
		{"hand-saws", "XYZ", true, "5", "500.50"},
		{"hand-saws", "ABC", true, "1", "99"},
		{"drills", "ABC", false, "", ""},
		{"found-items", "XYZ", false, "", ""},
	}
	for _, test := range tests {
		category, _ := c.Category(test.id)
		band, found := category.Band(test.currency)
		if found != test.found || found && (band.Min.String() != test.min || band.Max.String() != test.max) {
			t.Errorf("%s in %s: got %v %v, want %v %s to %s", test.id, test.currency, band, found, test.found,
				test.min, test.max)
		}
	}
}

func TestCategoriesDontShareWhatTheyGive(t *testing.T) {
	c := parsed(t)
	first, _ := c.Category("hand-saws")
	first.Chain[0], first.Flags[0] = "changed", "changed"
	second, _ := c.Category("hand-saws")
	if second.Chain[0] != "tools" || second.Flags[0] != "sharp" {
		t.Errorf("got %+v after a caller changed what an earlier answer gave", second)
	}
}

func TestLeafFindsTheCategoryAChainOfTopicsNames(t *testing.T) {
	c := parsed(t)
	tests := []struct {
		name   string
		topics []string
		want   string // empty for none
	}{
		{"a leaf and its ancestors", []string{"tools", "saws", "hand-saws"}, "hand-saws"},
		{"in any order", []string{"hand-saws", "tools", "saws"}, "hand-saws"},
		{"a leaf at the top", []string{"found-items"}, "found-items"},
		{"a chain with a gap", []string{"tools", "hand-saws"}, ""},
		{"a leaf alone", []string{"hand-saws"}, ""},
		{"no leaf", []string{"tools", "saws"}, ""},
		{"two leaves", []string{"tools", "saws", "hand-saws", "drills"}, ""},
		{"a topic given twice", []string{"tools", "drills", "drills"}, ""},
		{"a topic the catalogue doesn't have", []string{"tools", "drills", "cheap"}, ""},
		{"no topics", nil, ""},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, found := c.Leaf(test.topics)
			if found != (test.want != "") || found && got.ID != test.want {
				t.Errorf("got %q (%v), want %q", got.ID, found, test.want)
			}
		})
	}
}

// priced is a price of amount in currency, up to upTo when it's a range: upTo is empty for none.
func priced(t *testing.T, amount, currency, upTo string) nip99.Price {
	t.Helper()
	price := nip99.Price{Amount: mustAmount(t, amount), Currency: currency}
	if upTo != "" {
		price.UpTo = mustAmount(t, upTo)
	}
	return price
}

// mustAmount is text read as an amount.
func mustAmount(t *testing.T, text string) nip99.Amount {
	t.Helper()
	amount, err := nip99.ParseAmount(text)
	if err != nil {
		t.Fatal(err)
	}
	return amount
}

// A listing's labels are its price's bands, as the kits write them, and its attributes' buckets, each optional: a
// band's label names a band its price, or its price's range, reaches, in its currency, and its floor as the catalogue
// writes it; an attribute's names one of its category's, with a value its type takes, each once.
func TestCheckLabelsTakesThePricesBandsAndTheCategorysAttributes(t *testing.T) {
	c := parsed(t)
	none := nip99.Price{}
	tests := []struct {
		name     string
		category string
		labels   []string
		price    nip99.Price
		want     error
	}{
		{"every kind of value", "hand-saws", []string{"teeth:24", "power:cordless", "boxed", "weight:heavy"}, none,
			nil},
		{"no label, though an attribute is required", "hand-saws", nil, none, nil},
		{"a year", "drills", []string{"year:2015"}, none, nil},
		{"the band a price reaches", "hand-saws", []string{"price:XYZ:100"}, priced(t, "150", "XYZ", ""), nil},
		{"the bands a range reaches, beside an attribute", "hand-saws",
			[]string{"price:XYZ:100", "teeth:24", "price:XYZ:500"}, priced(t, "150", "XYZ", "600"), nil},
		{"the bands of a range given highest first", "hand-saws", []string{"price:XYZ:100", "price:XYZ:500"},
			priced(t, "600", "XYZ", "150"), nil},
		{"the lowest band, from 0", "hand-saws", []string{"price:XYZ:0"}, priced(t, "0.50", "XYZ", ""), nil},
		{"a band's floor itself", "hand-saws", []string{"price:XYZ:500"}, priced(t, "500.00", "XYZ", ""), nil},
		{"the top band, open above", "hand-saws", []string{"price:XYZ:1000"}, priced(t, "9999999", "XYZ", ""), nil},
		{"a band of a price paid each month", "hand-saws", []string{"price:XYZ:100"},
			nip99.Price{Amount: mustAmount(t, "150"), Currency: "XYZ", Frequency: "month"}, nil},
		{"a band the price doesn't reach", "hand-saws", []string{"price:XYZ:500"}, priced(t, "150", "XYZ", ""),
			catalogue.ErrLabel},
		{"a band above a range", "hand-saws", []string{"price:XYZ:1000"}, priced(t, "150", "XYZ", "600"),
			catalogue.ErrLabel},
		{"a band in another currency", "hand-saws", []string{"price:ABC:100"}, priced(t, "150", "XYZ", ""),
			catalogue.ErrLabel},
		{"a band the catalogue doesn't have", "hand-saws", []string{"price:XYZ:150"}, priced(t, "150", "XYZ", ""),
			catalogue.ErrLabel},
		{"a floor written another way", "hand-saws", []string{"price:XYZ:100.0"}, priced(t, "150", "XYZ", ""),
			catalogue.ErrLabel},
		{"a band with no price", "hand-saws", []string{"price:XYZ:0"}, none, catalogue.ErrLabel},
		{"a band given twice", "hand-saws", []string{"price:XYZ:100", "price:XYZ:100"}, priced(t, "150", "XYZ", ""),
			catalogue.ErrLabel},
		{"a price label with no band", "hand-saws", []string{"price:XYZ"}, priced(t, "150", "XYZ", ""),
			catalogue.ErrLabel},
		{"a price label with no value", "hand-saws", []string{"price"}, priced(t, "150", "XYZ", ""),
			catalogue.ErrLabel},
		{"another category's attribute", "hand-saws", []string{"teeth:24", "year:2015"}, none, catalogue.ErrLabel},
		{"no such attribute", "hand-saws", []string{"teeth:24", "colour:red"}, none, catalogue.ErrLabel},
		{"an attribute twice", "hand-saws", []string{"teeth:24", "teeth:25"}, none, catalogue.ErrLabel},
		{"an option the attribute doesn't have", "hand-saws", []string{"teeth:24", "power:solar"}, none,
			catalogue.ErrLabel},
		{"a number below the range", "hand-saws", []string{"teeth:0"}, none, catalogue.ErrLabel},
		{"a number above the range", "hand-saws", []string{"teeth:121"}, none, catalogue.ErrLabel},
		{"a number with a leading zero", "hand-saws", []string{"teeth:024"}, none, catalogue.ErrLabel},
		{"a number with a sign", "hand-saws", []string{"teeth:+24"}, none, catalogue.ErrLabel},
		{"a year of two digits", "drills", []string{"year:15"}, none, catalogue.ErrLabel},
		{"a year past the range", "drills", []string{"year:2031"}, none, catalogue.ErrLabel},
		{"a bucket the attribute doesn't have", "hand-saws", []string{"teeth:24", "weight:huge"}, none,
			catalogue.ErrLabel},
		{"a flag with a value", "hand-saws", []string{"teeth:24", "boxed:yes"}, none, catalogue.ErrLabel},
		{"a value with no name", "hand-saws", []string{"teeth:24", "power"}, none, catalogue.ErrLabel},
		{"an empty value", "hand-saws", []string{"teeth:"}, none, catalogue.ErrLabel},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			category, _ := c.Category(test.category)
			if got := category.CheckLabels(test.labels, test.price); got != test.want {
				t.Errorf("got %v, want %v", got, test.want)
			}
		})
	}
}

// A catalogue that names no price bands has the kits' standard ones: 0, then 1, 2 and 5 times each power of ten from
// 1 to 10,000,000, then 100,000,000; and one that names none at all takes no price's label.
func TestPriceBandsAreTheStandardOnesWhenTheCatalogueNamesNone(t *testing.T) {
	const noBands = `{"v": 1, "version": 1, "namespace": "shop", "categories": [{"id": "tools"}]}`
	standard, err := catalogue.Parse([]byte(noBands), 0)
	if err != nil {
		t.Fatal(err)
	}
	tools, _ := standard.Category("tools")
	floors := []string{"0", "1", "2", "5", "10", "20", "50", "100", "200", "500", "1000", "2000", "5000", "10000",
		"20000", "50000", "100000", "200000", "500000", "1000000", "2000000", "5000000", "10000000", "20000000",
		"50000000", "100000000"}
	for index, floor := range floors {
		amount := floor + ".5"
		if index == len(floors)-1 {
			amount = "999999999"
		}
		if err := tools.CheckLabels([]string{"price:XYZ:" + floor}, priced(t, amount, "XYZ", "")); err != nil {
			t.Errorf("a price of %s with the band from %s: got %v, want no error", amount, floor, err)
		}
	}
	all := make([]string, 0, len(floors))
	for _, floor := range floors {
		all = append(all, "price:XYZ:"+floor)
	}
	if err := tools.CheckLabels(all, priced(t, "0", "XYZ", "100000000")); err != nil {
		t.Errorf("a range over every band, with each band's label: got %v, want no error", err)
	}
	if err := tools.CheckLabels([]string{"price:XYZ:3"}, priced(t, "3", "XYZ", "")); err != catalogue.ErrLabel {
		t.Errorf("a band from 3, which the standard bands don't have: got %v, want %v", err, catalogue.ErrLabel)
	}
	none, err := catalogue.Parse([]byte(strings.Replace(noBands, `"namespace": "shop",`,
		`"namespace": "shop", "priceBands": [],`, 1)), 0)
	if err != nil {
		t.Fatal(err)
	}
	tools, _ = none.Category("tools")
	if err := tools.CheckLabels([]string{"price:XYZ:0"}, priced(t, "3", "XYZ", "")); err != catalogue.ErrLabel {
		t.Errorf("a band of a catalogue with none: got %v, want %v", err, catalogue.ErrLabel)
	}
}

// A listing gives its attributes' values in its specs, and a spec for every attribute its category requires, its own
// or an ancestor's; a spec of an attribute the category doesn't have is its reader's to skip.
func TestCheckSpecsNeedsEveryRequiredAttribute(t *testing.T) {
	c := parsed(t)
	tests := []struct {
		name     string
		category string
		specs    []string
		want     error
	}{
		{"the required one", "hand-saws", []string{"teeth"}, nil},
		{"the required one among others", "hand-saws", []string{"power", "colour", "teeth", "teeth"}, nil},
		{"a category that requires none", "found-items", nil, nil},
		{"another category's required one", "drills", []string{"year"}, nil},
		{"a required one inherited, missing", "hand-saws", nil, catalogue.ErrRequired},
		{"another attribute alone", "hand-saws", []string{"power"}, catalogue.ErrRequired},
		{"another category's required one, not this one's", "hand-saws", []string{"year"}, catalogue.ErrRequired},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			category, _ := c.Category(test.category)
			if got := category.CheckSpecs(test.specs); got != test.want {
				t.Errorf("got %v, want %v", got, test.want)
			}
		})
	}
}

// The zero Category, which Category and Leaf give for no category, has no attribute, no band and nothing required.
func TestTheZeroCategoryTakesNoLabelAndRequiresNoSpec(t *testing.T) {
	var zero catalogue.Category
	if err := zero.CheckLabels(nil, priced(t, "150", "XYZ", "")); err != nil {
		t.Errorf("no label: got %v, want no error", err)
	}
	for _, label := range []string{"teeth:24", "price:XYZ:100", "price:XYZ:0"} {
		if err := zero.CheckLabels([]string{label}, priced(t, "150", "XYZ", "")); err != catalogue.ErrLabel {
			t.Errorf("%q: got %v, want %v", label, err, catalogue.ErrLabel)
		}
	}
	if err := zero.CheckSpecs(nil); err != nil {
		t.Errorf("no spec: got %v, want no error", err)
	}
}

func TestSplitLabelGivesItsAttributesNameAndValue(t *testing.T) {
	tests := []struct {
		label, name, value string
		hasValue           bool
	}{
		{"power:cordless", "power", "cordless", true},
		{"aspect:16:9", "aspect", "16:9", true}, // a value may hold a colon, a name never does
		{"boxed", "boxed", "", false},           // a flag
		{"teeth:", "teeth", "", true},
	}
	for _, test := range tests {
		name, value, hasValue := catalogue.SplitLabel(test.label)
		if name != test.name || value != test.value || hasValue != test.hasValue {
			t.Errorf("%q: got %q, %q, %v, want %q, %q, %v", test.label, name, value, hasValue, test.name, test.value,
				test.hasValue)
		}
	}
}

// A price's labels are those CheckLabels reads as naming a band; every other label is an attribute's.
func TestIsPriceLabelTellsAPricesLabelsFromAnAttributes(t *testing.T) {
	tests := []struct {
		label string
		want  bool
	}{
		{"price:XYZ:500", true},
		{"price:XYZ", true}, // names no band, but no attribute either: none is named "price"
		{"price", true},
		{"power:cordless", false},
		{"priced:500", false},
		{"power:price", false},
		{"Price:XYZ:500", false},
		{"boxed", false},
		{"", false},
	}
	for _, test := range tests {
		if got := catalogue.IsPriceLabel(test.label); got != test.want {
			t.Errorf("%q: got %v, want %v", test.label, got, test.want)
		}
	}
}

func TestParseRefusesACatalogueThatBreaksItsFormat(t *testing.T) {
	tests := []struct {
		name     string
		from, to string // a change to the fixture
		want     strict.Errors
	}{
		{"another format", `"v": 1`, `"v": 2`, strict.Errors{{Path: "$.v", Problem: catalogue.UnknownFormat}}},
		{"no version", `"version": 3,`, ``, strict.Errors{{Path: "$.version", Problem: catalogue.NotAVersion}}},
		{"an unknown key", `"namespace": "shop",`, `"namespace": "shop", "colour": "red",`,
			strict.Errors{{Path: "$.colour", Problem: strict.UnknownKey}}},
		{"a namespace with a space", `"namespace": "shop"`, `"namespace": "a shop"`,
			strict.Errors{{Path: "$.namespace", Problem: catalogue.BadName}}},
		{"an attribute name with a colon", `"name": "boxed", "type"`, `"name": "box:ed", "type"`,
			strict.Errors{{Path: "$.attributes[4].name", Problem: catalogue.BadName},
				{Path: "$.categories[0].attributes[1].name", Problem: catalogue.UnknownAttribute}}},
		{"an attribute given twice", `{"name": "boxed", "type": "flag"}`,
			`{"name": "boxed", "type": "flag"}, {"name": "boxed", "type": "flag"}`,
			strict.Errors{{Path: "$.attributes[5].name", Problem: catalogue.Repeated}}},
		{"an unknown type", `"type": "flag"`, `"type": "colour"`,
			strict.Errors{{Path: "$.attributes[4].type", Problem: catalogue.UnknownType}}},
		{"a range backwards", `"min": 1, "max": 120`, `"min": 120, "max": 1`,
			strict.Errors{{Path: "$.attributes[2]", Problem: catalogue.WrongSettings}}},
		{"a flag with values", `"type": "flag"`, `"type": "flag", "values": ["yes"]`,
			strict.Errors{{Path: "$.attributes[4]", Problem: catalogue.WrongSettings}}},
		{"an option given twice", `["corded", "cordless"]`, `["corded", "corded"]`,
			strict.Errors{{Path: "$.attributes[1].values[1]", Problem: catalogue.Repeated}}},
		{"buckets out of order", `"from": 5000`, `"from": 0`,
			strict.Errors{{Path: "$.attributes[3]", Problem: catalogue.WrongSettings}}},
		{"a year out of the calendar", `"min": 1950`, `"min": 0`,
			strict.Errors{{Path: "$.attributes[0]", Problem: catalogue.WrongSettings}}},
		{"a category in capitals", `{"id": "found-items"`, `{"id": "Found-Items"`,
			strict.Errors{{Path: "$.categories[4].id", Problem: catalogue.BadName}}},
		{"a category given twice", `{"id": "found-items"`, `{"id": "drills"`,
			strict.Errors{{Path: "$.categories[4].id", Problem: catalogue.Repeated}}},
		{"an unknown parent", `"parent": "saws"`, `"parent": "blades"`,
			strict.Errors{{Path: "$.categories[2].parent", Problem: catalogue.UnknownParent}}},
		{"a cycle", `{"id": "tools",`, `{"id": "tools", "parent": "hand-saws",`,
			strict.Errors{{Path: "$.categories[0].parent", Problem: catalogue.Cycle}}},
		{"an unknown attribute", `[{"name": "weight"}]`, `[{"name": "colour"}]`,
			strict.Errors{{Path: "$.categories[2].attributes[0].name", Problem: catalogue.UnknownAttribute}}},
		{"an attribute an ancestor gives", `[{"name": "weight"}]`, `[{"name": "power"}]`,
			strict.Errors{{Path: "$.categories[2].attributes[0].name", Problem: catalogue.Repeated}}},
		{"an unknown price need", `"price": "none"`, `"price": "free"`,
			strict.Errors{{Path: "$.categories[4].price", Problem: catalogue.BadPrice}}},
		{"a band backwards", `"min": "1", "max": "99"`, `"min": "99", "max": "1"`,
			strict.Errors{{Path: "$.categories[2].bands[1]", Problem: catalogue.BadBand}}},
		{"a band with a sign", `"min": "1", "max": "99"`, `"min": "-1", "max": "99"`,
			strict.Errors{{Path: "$.categories[2].bands[1]", Problem: catalogue.BadBand}}},
		{"a currency given twice", `"currency": "ABC"`, `"currency": "XYZ"`,
			strict.Errors{{Path: "$.categories[2].bands[1].currency", Problem: catalogue.Repeated}}},
		{"a band where no price is taken", `"price": "none"`,
			`"price": "none", "bands": [{"currency": "XYZ", "min": "1", "max": "2"}]`,
			strict.Errors{{Path: "$.categories[4].bands", Problem: catalogue.BadBand}}},
		{"a flag in capitals", `["blade"]`, `["Blade"]`,
			strict.Errors{{Path: "$.categories[1].flags[0]", Problem: catalogue.BadName}}},
		{"an attribute named as the price's labels", `{"name": "boxed", "type": "flag"}`,
			`{"name": "price", "type": "flag"}`,
			strict.Errors{{Path: "$.attributes[4].name", Problem: catalogue.Reserved},
				{Path: "$.categories[0].attributes[1].name", Problem: catalogue.UnknownAttribute}}},
		{"a price band with an exponent", `"1000", "0"`, `"1e3", "0"`,
			strict.Errors{{Path: "$.priceBands[0]", Problem: catalogue.BadPriceBand}}},
		{"a price band with a sign", `"1000", "0"`, `"-1000", "0"`,
			strict.Errors{{Path: "$.priceBands[0]", Problem: catalogue.BadPriceBand}}},
		{"a price band with a zero after its point", `"500", "100"`, `"500", "100.50"`,
			strict.Errors{{Path: "$.priceBands[3]", Problem: catalogue.BadPriceBand}}},
		{"a price band with a leading zero", `"500", "100"`, `"500", "0100"`,
			strict.Errors{{Path: "$.priceBands[3]", Problem: catalogue.BadPriceBand}}},
		{"a price band given twice", `"500", "100"`, `"500", "500"`,
			strict.Errors{{Path: "$.priceBands[3]", Problem: catalogue.Repeated}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			document := strings.Replace(string(fixture(t)), test.from, test.to, 1)
			if document == string(fixture(t)) {
				t.Fatalf("the change %q didn't apply", test.from)
			}
			testkit.CheckSeeds(t, "FuzzParse", []byte(document))
			if _, err := catalogue.Parse([]byte(document), 0); !equalErrors(err, test.want) {
				t.Errorf("got %v, want %v", err, test.want)
			}
		})
	}
}

func TestParseRefusesACatalogueWithNoCategories(t *testing.T) {
	document := `{"v": 1, "version": 1, "namespace": "shop", "attributes": [], "categories": []}`
	want := strict.Errors{{Path: "$.categories", Problem: catalogue.NoCategories}}
	testkit.CheckSeeds(t, "FuzzParse", []byte(document))
	if _, err := catalogue.Parse([]byte(document), 0); !equalErrors(err, want) {
		t.Errorf("got %v, want %v", err, want)
	}
}

func TestParseRefusesAChainDeeperThanItsBound(t *testing.T) {
	var categories []string
	for depth := range 17 {
		entry := `{"id": "c` + string(rune('a'+depth)) + `"`
		if depth > 0 {
			entry += `, "parent": "c` + string(rune('a'+depth-1)) + `"`
		}
		categories = append(categories, entry+`}`)
	}
	document := `{"v": 1, "version": 1, "namespace": "shop", "categories": [` + strings.Join(categories, ",") + `]}`
	want := strict.Errors{{Path: "$.categories[16].parent", Problem: catalogue.TooDeep}}
	testkit.CheckSeeds(t, "FuzzParse", []byte(document))
	if _, err := catalogue.Parse([]byte(document), 0); !equalErrors(err, want) {
		t.Errorf("got %v, want %v", err, want)
	}
}

// equalErrors reports whether err is exactly want, or nil when want is.
func equalErrors(err error, want strict.Errors) bool {
	if want == nil {
		return err == nil
	}
	got, isErrors := errors.AsType[strict.Errors](err)
	return isErrors && slices.Equal(got, want)
}

func TestParseRefusesACycleLongerThanTheDepthBound(t *testing.T) {
	var categories []string
	for index := range 20 {
		parent := string(rune('a' + (index+1)%20))
		categories = append(categories, `{"id": "c`+string(rune('a'+index))+`", "parent": "c`+parent+`"}`)
	}
	document := `{"v": 1, "version": 1, "namespace": "shop", "categories": [` + strings.Join(categories, ",") + `]}`
	testkit.CheckSeeds(t, "FuzzParse", []byte(document))
	if c, err := catalogue.Parse([]byte(document), 0); err == nil {
		_, found := c.Category("ca")
		t.Errorf("got a catalogue (ca found: %v), want a refusal: every category is its own ancestor", found)
	}
}

func TestParseRefusesACycleOnceWhereverItsFirstWalkStarts(t *testing.T) {
	tests := []struct {
		name       string
		categories string
		want       strict.Errors
	}{
		{"a category below a cycle, given first",
			`{"id": "below", "parent": "a"}, {"id": "a", "parent": "b"}, {"id": "b", "parent": "a"}`,
			strict.Errors{{Path: "$.categories[1].parent", Problem: catalogue.Cycle}}},
		{"a cycle entered at the category given after the other",
			`{"id": "below", "parent": "b"}, {"id": "a", "parent": "b"}, {"id": "b", "parent": "a"}`,
			strict.Errors{{Path: "$.categories[1].parent", Problem: catalogue.Cycle}}},
		{"a category below a category its own parent, given first",
			`{"id": "below", "parent": "self"}, {"id": "self", "parent": "self"}`,
			strict.Errors{{Path: "$.categories[1].parent", Problem: catalogue.Cycle}}},
		{"a category its own parent", `{"id": "self", "parent": "self"}`,
			strict.Errors{{Path: "$.categories[0].parent", Problem: catalogue.Cycle}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			document := `{"v": 1, "version": 1, "namespace": "shop", "categories": [` + test.categories + `]}`
			testkit.CheckSeeds(t, "FuzzParse", []byte(document))
			if _, err := catalogue.Parse([]byte(document), 0); !equalErrors(err, test.want) {
				t.Errorf("got %v, want %v", err, test.want)
			}
		})
	}
}
