package catalogue

import (
	"slices"
	"sort"
	"strconv"
	"strings"

	"github.com/noidme-git/NamusKit/relay/nip99"
)

// Error is a refusal of this package's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

// What CheckLabels and CheckSpecs refuse a listing with. Neither repeats a label or a spec.
const (
	// ErrLabel is a label that's neither one of the bands the listing's price reaches nor one of the category's
	// attributes with a value its type takes; or a label, or an attribute, given twice.
	ErrLabel Error = "catalogue: a label the category doesn't take"
	// ErrRequired is a required attribute with no spec.
	ErrRequired Error = "catalogue: a required attribute with no spec"
)

// priceLabel is the name of a price's labels, as in "price:XYZ:500", which no attribute has.
const priceLabel = "price"

// The attributes' types.
const (
	typeEnum   = "enum"
	typeInt    = "int"
	typeYear   = "year"
	typeBucket = "bucket"
	typeFlag   = "flag"
)

// attribute is what a label of one attribute may say.
type attribute struct {
	kind     string   // its type
	values   []string // an enum's values, or a bucket's buckets' values
	min, max int64    // an int's or a year's range, its ends included
}

// CheckLabels checks a listing's labels in the catalogue's namespace, their values as l tags give them, with price the
// listing's price: each label is one of the price's, naming a band the price or its range reaches, in its currency
// (see the package's doc), or one of the category's attributes, with a value its type takes; no label is given twice,
// and no attribute labelled twice. None is required. It returns ErrLabel for the first label that breaks that, and
// nil for labels the category takes. The zero Category takes no label.
func (c Category) CheckLabels(labels []string, price nip99.Price) error {
	if c.of == nil {
		if len(labels) > 0 {
			return ErrLabel
		}
		return nil
	}
	priced := c.of.priceBands.labels(price)
	given := make(map[string]bool, len(labels))
	labelled := make(map[string]bool, len(labels))
	for _, label := range labels {
		if given[label] {
			return ErrLabel
		}
		given[label] = true
		name, value, hasValue := SplitLabel(label)
		if IsPriceLabel(label) {
			if !slices.Contains(priced, label) {
				return ErrLabel
			}
			continue
		}
		a, found := c.of.attributes[name]
		if !found || labelled[name] || !a.takes(value, hasValue) {
			return ErrLabel
		}
		labelled[name] = true
	}
	return nil
}

// CheckSpecs checks the names of the attributes a listing's specs give, as its spec tags name them: each attribute the
// category requires, its own or an ancestor's, is among them. It returns ErrRequired when one isn't, and nil
// otherwise. A spec of an attribute the category doesn't have is its reader's to skip, as the kits do.
func (c Category) CheckSpecs(names []string) error {
	if c.of == nil {
		return nil
	}
	for _, name := range c.of.required {
		if !slices.Contains(names, name) {
			return ErrRequired
		}
	}
	return nil
}

// priceBands are the floors of a catalogue's price bands, ascending, each once.
type priceBands []nip99.Amount

// standardPriceBands are the floors of a catalogue's price bands when it names none, the kits' standard ones: 0,
// then 1, 2 and 5 times each power of ten from 1 to 10,000,000, then 100,000,000.
func standardPriceBands() priceBands {
	floors := priceBands{wholeAmount(0)}
	for power := int64(1); power <= 10_000_000; power *= 10 {
		for _, times := range []int64{1, 2, 5} {
			floors = append(floors, wholeAmount(times*power))
		}
	}
	return append(floors, wholeAmount(100_000_000))
}

// wholeAmount is the amount of a whole number from 0.
func wholeAmount(n int64) nip99.Amount {
	amount, _ := nip99.ParseAmount(strconv.FormatInt(n, 10)) // a whole number's digits are always an amount
	return amount
}

// labels are the labels of the bands price reaches, lowest first: "price:", its currency, ":" and each band's floor.
// A range, from the price's amount to its upper amount in either order, reaches each band it overlaps. None for no
// price, or a price below the lowest band.
func (b priceBands) labels(price nip99.Price) []string {
	if price.IsZero() || len(b) == 0 {
		return nil
	}
	low, high := price.Amount, price.Amount
	if !price.UpTo.IsZero() {
		if price.UpTo.Compare(low) < 0 {
			low = price.UpTo
		} else {
			high = price.UpTo
		}
	}
	if low.Compare(b[0]) < 0 {
		low = b[0]
	}
	if low.Compare(high) > 0 {
		return nil
	}
	start, end := b.holding(low), b.holding(high)
	labels := make([]string, 0, end-start+1)
	for _, floor := range b[start : end+1] {
		labels = append(labels, priceLabel+":"+price.Currency+":"+floor.String())
	}
	return labels
}

// holding is the index of the band that holds amount, which is at least the lowest floor: the last whose floor isn't
// above it.
func (b priceBands) holding(amount nip99.Amount) int {
	return sort.Search(len(b), func(i int) bool { return b[i].Compare(amount) > 0 }) - 1
}

// SplitLabel splits a label, as an l tag gives it, into its attribute's name and its value: the name is what comes
// before the first colon, as no attribute's name holds one, and the value all that comes after it. A label with no
// colon is a flag's: its name alone, with no value, and hasValue false. Every reader of a label's attribute splits it
// here, so the format has one owner.
func SplitLabel(label string) (name, value string, hasValue bool) {
	return strings.Cut(label, ":")
}

// IsPriceLabel reports whether a label, as an l tag gives it, belongs to a listing's price rather than to one of its
// attributes: its name, as SplitLabel gives it, is "price", as in "price:XYZ:500". It says nothing of whether the
// label names a band the price reaches, which is CheckLabels's.
func IsPriceLabel(label string) bool {
	name, _, _ := SplitLabel(label)
	return name == priceLabel
}

// takes reports whether a label of the attribute may give value, or no value when hasValue is false.
func (a attribute) takes(value string, hasValue bool) bool {
	if a.kind == typeFlag || !hasValue {
		return a.kind == typeFlag && !hasValue
	}
	switch a.kind {
	case typeEnum, typeBucket:
		return slices.Contains(a.values, value)
	case typeYear:
		if len(value) != 4 {
			return false
		}
	}
	number, isNumber := parseWhole(value)
	return isNumber && number >= a.min && number <= a.max
}

// parseWhole reads text as a whole number in decimal: an optional minus, then digits with no leading zero, but for 0
// alone; "-0" isn't one.
func parseWhole(text string) (int64, bool) {
	digits := strings.TrimPrefix(text, "-")
	if digits == "" || digits[0] == '0' && (len(digits) > 1 || len(digits) < len(text)) {
		return 0, false
	}
	for _, c := range []byte(digits) {
		if c < '0' || c > '9' {
			return 0, false
		}
	}
	number, err := strconv.ParseInt(text, 10, 64)
	return number, err == nil
}
