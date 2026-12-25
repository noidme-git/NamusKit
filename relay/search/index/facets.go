package index

import (
	"cmp"
	"slices"
	"strconv"

	"github.com/noidme-git/NamusKit/relay/catalogue"
	"github.com/noidme-git/NamusKit/relay/nip99"
	"github.com/noidme-git/NamusKit/relay/search/query"
)

// label is a label in the namespace, as catalogue.SplitLabel splits it: an attribute's name and its value, or a
// flag's name alone. The index keys labels by their parts, so the label's format stays catalogue's.
type label struct {
	name, value string
	hasValue    bool
}

// labelOf splits text, a whole label, into its parts.
func labelOf(text string) label {
	name, value, hasValue := catalogue.SplitLabel(text)
	return label{name: name, value: value, hasValue: hasValue}
}

// gives reports whether the label gives what spec asks of its attribute: the value it names, or a whole number in
// decimal in the range it gives.
func (l label) gives(spec query.Spec) bool {
	if l.name != spec.Name || !l.hasValue {
		return false
	}
	if spec.Range == nil {
		return l.value == spec.Value
	}
	number, err := strconv.ParseInt(l.value, 10, 64)
	return err == nil && within(float64(number), *spec.Range)
}

// within reports whether number lies in r, both ends included.
func within(number float64, r query.Range) bool {
	return number >= r.Min && number <= r.Max
}

// amount is price's amount as a number, as rank reads it to order by price, and whether the document has a price.
func amount(price nip99.Price) (float64, bool) {
	if price.IsZero() {
		return 0, false
	}
	number, err := strconv.ParseFloat(price.Amount.String(), 64)
	return number, err == nil
}

// union gives the documents the lists of any of keys hold, each once, in the order the index took them.
func union[K comparable](lists map[K]postings, keys []K) postings {
	var found postings
	for _, key := range keys {
		found = append(found, lists[key]...)
	}
	slices.SortFunc(found, func(a, b *entry) int {
		return cmp.Compare(a.slot, b.slot)
	})
	return slices.Compact(found)
}

// byPrice orders documents with a price, the cheapest first, then in the order the index took them.
func byPrice(a, b *entry) int {
	if order := cmp.Compare(a.price, b.price); order != 0 {
		return order
	}
	return cmp.Compare(a.slot, b.slot)
}

// pricedIn gives the documents whose price lies in r, both ends included, the cheapest first.
func (x *Index) pricedIn(r query.Range) []*entry {
	low, _ := slices.BinarySearchFunc(x.prices, r.Min, func(e *entry, least float64) int {
		return cmp.Compare(e.price, least)
	})
	high, _ := slices.BinarySearchFunc(x.prices, r.Max, func(e *entry, most float64) int {
		if e.price <= most {
			return -1
		}
		return 1
	})
	return x.prices[low:max(low, high)]
}

// distinct gives values, each once, in the order they're first given.
func distinct(values []string) []string {
	var once []string
	for _, value := range values {
		if !slices.Contains(once, value) {
			once = append(once, value)
		}
	}
	return once
}
