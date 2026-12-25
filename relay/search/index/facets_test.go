package index_test

import (
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/geohash"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// check runs each test's filter through w's Search, and compares the listings it finds, in order.
func check(t *testing.T, w *world, tests []filterTest) {
	t.Helper()
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := w.search(test.filter); !slices.Equal(got, test.want) {
				t.Errorf("Search = %v, want %v", got, test.want)
			}
		})
	}
}

// filterTest is a filter, and the listings it finds, in order.
type filterTest struct {
	name   string
	filter nostr.Filter
	want   []int
}

func TestAnAreaFindsTheListingsTaggedWithItsCells(t *testing.T) {
	const centre = "tdr1y4"
	around, err := geohash.Neighbours(centre)
	if err != nil {
		t.Fatal(err)
	}
	w := newWorld(t)
	w.put(listing(1, "drill", place(t, centre)...))
	w.put(listing(2, "drill", place(t, around[2])...))  // the cell east of the centre's
	w.put(listing(3, "saw", []string{"g", centre[:4]})) // a place only as fine as the centre's length-4 cell
	w.put(listing(4, "drill", place(t, "u4pruy")...))   // far away
	w.put(listing(5, "drill"))                          // no place
	near := "near:" + centre
	check(t, w, []filterTest{
		{"within 100 m: the centre's own cell, at length 6", text(near + " within:0.1"), []int{1}},
		{"within 30 km: the cells of length 4 around it", text(near + " within:30"), []int{1, 2, 3}},
		{"words in the area", text("drill " + near + " within:30"), []int{1, 2}},
		{"a cell, as #g gives it", nostr.Filter{Tags: map[string][]string{"g": {centre}}}, []int{1}},
		{"another cell", nostr.Filter{Tags: map[string][]string{"g": {"u4pruy"}}}, []int{4}},
		{"an area and a cell outside it", with(nostr.Filter{Tags: map[string][]string{"g": {"u4pruy"}}},
			near+" within:30"), nil},
	})
}

func TestACategoryFindsItsListingsAndItsChildrens(t *testing.T) {
	w := newWorld(t)
	w.put(listing(1, "cordless", []string{"t", "tools"}, []string{"t", "drills"}))
	w.put(listing(2, "", []string{"t", "tools"}, []string{"t", "saws"}))
	w.put(listing(3, "cordless", []string{"t", "vehicles"}, []string{"t", "bikes"}))
	topics := func(values ...string) nostr.Filter {
		return nostr.Filter{Tags: map[string][]string{"t": values}}
	}
	check(t, w, []filterTest{
		{"a parent category", topics("tools"), []int{1, 2}},
		{"a leaf", topics("saws"), []int{2}},
		{"either of two", topics("saws", "bikes"), []int{2, 3}},
		{"a category no listing names", topics("boats"), nil},
		{"a tag condition with no values", topics(), nil},
		{"a category and words", with(topics("tools"), "cordless"), []int{1}},
	})
}

func TestAPriceRangeFindsThePricesInItEndsIncluded(t *testing.T) {
	w := newWorld(t)
	price := func(amount string) []string { return []string{"price", amount, "XYZ"} }
	w.put(listing(1, "", price("100")))
	w.put(listing(2, "", price("499.99")))
	w.put(listing(3, "", price("500")))
	w.put(listing(4, "", price("1500.50")))
	w.put(listing(5, ""))
	check(t, w, []filterTest{
		{"both ends", text("price:100..500"), []int{1, 2, 3}},
		{"up to a price", text("price:..499.99"), []int{1, 2}},
		{"from a price", text("price:500.."), []int{3, 4}},
		{"a range no price is in", text("price:0..99"), nil},
		{"dearest first", text("price:100..500 sort:price-desc"), []int{3, 2, 1}},
		{"cheapest first", text("price:100.. sort:price-asc"), []int{1, 2, 3, 4}},
		{"cheapest first, with no price last", text("sort:price-asc"), []int{1, 2, 3, 4, 5}},
	})
}

func TestLabelsInTheNamespaceAreFacetsAndSpecs(t *testing.T) {
	w := newWorld(t)
	w.put(listing(1, "", []string{"l", "power:cordless", namespace}, []string{"l", "teeth:24", namespace}))
	w.put(listing(2, "", []string{"l", "power:corded", namespace}, []string{"l", "teeth:40", namespace}))
	w.put(listing(3, "", []string{"l", "boxed", namespace}, []string{"l", "power:cordless", "elsewhere"}))
	labels := func(values ...string) nostr.Filter {
		return nostr.Filter{Tags: map[string][]string{"l": values}}
	}
	check(t, w, []filterTest{
		{"a label", labels("power:cordless"), []int{1}},
		{"a flag", labels("boxed"), []int{3}},
		{"a spec's value", text("spec:power=cordless"), []int{1}},
		{"a spec's range", text("spec:teeth=20..30"), []int{1}},
		{"a spec's range, open above", text("spec:teeth=30.."), []int{2}},
		{"a spec's range no value is in", text("spec:teeth=..10"), nil},
		{"two specs, both held", text("spec:power=corded spec:teeth=30.."), []int{2}},
		{"two specs, one held", text("spec:power=cordless spec:teeth=30.."), nil},
		{"a value a flag doesn't have", text("spec:boxed=yes"), nil},
	})
}

// manyIDs gives n IDs of listings no test puts, from 10,000 on.
func manyIDs(n int) []string {
	ids := make([]string, n)
	for index := range ids {
		ids[index] = id(10000 + index)
	}
	return ids
}

func TestTheFiltersOtherConditionsApply(t *testing.T) {
	w := newWorld(t)
	w.put(listing(1, "drill"))
	w.put(madeAt(listing(2, "drill drill"), start.Add(day)))
	w.put(madeBy(madeAt(listing(3, "drill"), start.Add(2*day)), key(2)))
	since, until, one := start.Add(day).Unix(), start.Add(day).Unix(), int64(1)
	check(t, w, []filterTest{
		{"authors", with(nostr.Filter{Authors: []string{key(2)}}, "drill"), []int{3}},
		{"kinds", with(nostr.Filter{Kinds: []nostr.Kind{listingKind}}, "drill"), []int{2, 1, 3}},
		{"another kind", with(nostr.Filter{Kinds: []nostr.Kind{listingKind + 1}}, "drill"), nil},
		{"IDs", with(nostr.Filter{IDs: []string{id(1), id(3)}}, "drill"), []int{1, 3}},
		{"made since", with(nostr.Filter{Since: &since}, "drill"), []int{2, 3}},
		{"made until", with(nostr.Filter{Until: &until}, "drill"), []int{2, 1}},
		{"a tag no document keeps", nostr.Filter{Tags: map[string][]string{"e": {id(1)}}}, nil},
		{"no IDs listed", with(nostr.Filter{IDs: []string{}}, "drill"), nil},
		{"no authors listed", with(nostr.Filter{Authors: []string{}}, "drill"), nil},
		{"no kinds listed", with(nostr.Filter{Kinds: []nostr.Kind{}}, "drill"), nil},
		{"many IDs, one held", with(nostr.Filter{IDs: append(manyIDs(1000), id(2))}, "drill"), []int{2}},
		{"a limit keeps the first", with(nostr.Filter{Limit: &one}, "drill"), []int{2}},
	})
}
