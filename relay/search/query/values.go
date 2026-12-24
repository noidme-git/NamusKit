package query

import (
	"math"
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"
)

// splitExtension splits a token into an extension's key and value: a key of a lowercase ASCII letter, then lowercase
// letters, digits and hyphens, a colon, and the rest. A token of another shape isn't an extension.
func splitExtension(token string) (key, value string, isExtension bool) {
	key, value, found := strings.Cut(token, ":")
	if !found || key == "" || key[0] < 'a' || key[0] > 'z' {
		return "", "", false
	}
	for index := range len(key) {
		if c := key[index]; (c < 'a' || c > 'z') && (c < '0' || c > '9') && c != '-' {
			return "", "", false
		}
	}
	return key, value, true
}

// isKnown reports whether the sort is one sort: names.
func (s Sort) isKnown() bool {
	switch s {
	case SortRelevance, SortNew, SortPriceAscending, SortPriceDescending, SortNear:
		return true
	}
	return false
}

// longestNumber is the most bytes a number in a query may take.
const longestNumber = 32

// parseNumber reads a number from 0: ASCII digits, then optionally a point and more digits, at most 32 bytes.
func parseNumber(text string) (float64, bool) {
	whole, fraction, hasPoint := strings.Cut(text, ".")
	if len(text) > longestNumber || !isDigits(whole) || hasPoint && !isDigits(fraction) {
		return 0, false
	}
	number, err := strconv.ParseFloat(text, 64)
	return number, err == nil
}

// isDigits reports whether text is one or more ASCII digits.
func isDigits(text string) bool {
	if text == "" {
		return false
	}
	for index := range len(text) {
		if text[index] < '0' || text[index] > '9' {
			return false
		}
	}
	return true
}

// parseRange reads min..max, either end left out but not both, each a number parseNumber reads, the lower first.
func parseRange(text string) (Range, bool) {
	low, high, found := strings.Cut(text, "..")
	if !found || low == "" && high == "" {
		return Range{}, false
	}
	span := Range{Min: 0, Max: math.Inf(1)}
	if low != "" {
		number, isNumber := parseNumber(low)
		if !isNumber {
			return Range{}, false
		}
		span.Min = number
	}
	if high != "" {
		number, isNumber := parseNumber(high)
		if !isNumber {
			return Range{}, false
		}
		span.Max = number
	}
	return span, span.Min <= span.Max
}

// parseSpec reads name=value or name=min..max: a value with ".." is a range.
func parseSpec(text string) (Spec, bool) {
	name, value, found := strings.Cut(text, "=")
	if !found || !isName(name) {
		return Spec{}, false
	}
	if strings.Contains(value, "..") {
		span, isRange := parseRange(value)
		return Spec{Name: name, Range: &span}, isRange
	}
	return Spec{Name: name, Value: value}, isSpecValue(value)
}

// longestName is the most bytes a name or a spec's value may take.
const longestName = 64

// isName reports whether text is 1 to 64 lowercase ASCII letters, digits, hyphens and underscores.
func isName(text string) bool {
	if text == "" || len(text) > longestName {
		return false
	}
	for index := range len(text) {
		if c := text[index]; (c < 'a' || c > 'z') && (c < '0' || c > '9') && c != '-' && c != '_' {
			return false
		}
	}
	return true
}

// isSpecValue reports whether text is 1 to 64 bytes of valid UTF-8 with no control character.
func isSpecValue(text string) bool {
	if text == "" || len(text) > longestName || !utf8.ValidString(text) {
		return false
	}
	return strings.IndexFunc(text, unicode.IsControl) < 0
}
