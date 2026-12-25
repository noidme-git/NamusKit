package catalogue

import (
	"slices"
	"strconv"
	"strings"
)

// Error is a refusal of this package's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

// What CheckLabels refuses labels with. Neither repeats a label.
const (
	// ErrLabel is a label that isn't one of the category's attributes with a value its type takes, or an attribute
	// labelled twice.
	ErrLabel Error = "catalogue: a label the category doesn't take"
	// ErrRequired is a required attribute with no label.
	ErrRequired Error = "catalogue: a required attribute with no label"
)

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

// CheckLabels checks a listing's labels in the catalogue's namespace, their values as l tags give them, against the
// category's attributes: each label is one of them, with a value its type takes, each attribute is labelled at most
// once, and every required one is. It returns ErrLabel for the first label that breaks that, else ErrRequired when a
// required attribute has no label, and nil for labels the category takes.
func (c Category) CheckLabels(labels []string) error {
	if c.of == nil {
		return ErrLabel
	}
	labelled := make(map[string]bool, len(labels))
	for _, label := range labels {
		name, value, hasValue := SplitLabel(label)
		a, found := c.of.attributes[name]
		if !found || labelled[name] || !a.takes(value, hasValue) {
			return ErrLabel
		}
		labelled[name] = true
	}
	for _, name := range c.of.required {
		if !labelled[name] {
			return ErrRequired
		}
	}
	return nil
}

// SplitLabel splits a label, as an l tag gives it, into its attribute's name and its value: the name is what comes
// before the first colon, as no attribute's name holds one, and the value all that comes after it. A label with no
// colon is a flag's: its name alone, with no value, and hasValue false. Every reader of a label's attribute splits it
// here, so the format has one owner.
func SplitLabel(label string) (name, value string, hasValue bool) {
	return strings.Cut(label, ":")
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
