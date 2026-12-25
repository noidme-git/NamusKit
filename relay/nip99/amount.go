package nip99

import "strings"

// maxAmountLength is the most characters an amount's text takes, digits and point together: room for any price, and
// a bound on the work a made-up one costs.
const maxAmountLength = 32

// Amount is a price's amount, as a plain decimal gives it: one or more digits, with no leading zero unless the
// digit before the point is the only one, then optionally a point and one or more digits; no sign, no exponent, no
// separators and no spaces, in at most 32 characters. It's exact: no amount is rounded. The zero Amount is none, and
// compares below every amount.
type Amount struct {
	whole    string // the digits before the point; empty only in the zero Amount
	fraction string // the digits after it, as written; empty for none
}

// ParseAmount reads text as an amount, and returns ErrAmount for any other text.
func ParseAmount(text string) (Amount, error) {
	whole, fraction, hasPoint := strings.Cut(text, ".")
	if len(text) > maxAmountLength || !isDigits(whole) || len(whole) > 1 && whole[0] == '0' ||
		hasPoint && !isDigits(fraction) {
		return Amount{}, ErrAmount
	}
	return Amount{whole: whole, fraction: fraction}, nil
}

// isDigits reports whether text is one or more ASCII digits.
func isDigits(text string) bool {
	if text == "" {
		return false
	}
	for _, c := range []byte(text) {
		if c < '0' || c > '9' {
			return false
		}
	}
	return true
}

// String is the amount's text, as it was written; empty for the zero Amount.
func (a Amount) String() string {
	if a.fraction == "" {
		return a.whole
	}
	return a.whole + "." + a.fraction
}

// Decimals is how many digits the amount has after its point, as written: 2 for 1.50, and 0 for 1 and for the zero
// Amount.
func (a Amount) Decimals() int {
	return len(a.fraction)
}

// WholeDigits is how many digits the amount has before its point: 4 for 1500.50, 1 for 0.05, and 0 for the zero
// Amount. An amount has no leading zero, so one with n digits before its point is below 10 to the n, however many
// decimals it's written with.
func (a Amount) WholeDigits() int {
	return len(a.whole)
}

// IsZero reports whether a is the zero Amount, which is no amount: 0 is an amount.
func (a Amount) IsZero() bool {
	return a.whole == ""
}

// Compare compares a's value with b's: -1 when it's less, 0 when they're equal, however each is written (1.5 and
// 1.50), and +1 when it's more.
func (a Amount) Compare(b Amount) int {
	if len(a.whole) != len(b.whole) {
		if len(a.whole) < len(b.whole) {
			return -1
		}
		return 1
	}
	if order := strings.Compare(a.whole, b.whole); order != 0 {
		return order
	}
	// With their trailing zeros gone, two fractions' digits compare as their values do.
	return strings.Compare(strings.TrimRight(a.fraction, "0"), strings.TrimRight(b.fraction, "0"))
}
