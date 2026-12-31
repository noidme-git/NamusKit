package nip99

import "strings"

// Error is a refusal of this package's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

// ErrAmount is text that isn't an amount (ParseAmount).
const ErrAmount Error = "nip99: not a plain decimal amount"

// Problem is what is wrong with one of a listing's fields.
type Problem string

// The problems Read finds. None repeats what the field holds.
const (
	// NotAddressable is an event of a kind that isn't addressable, so it has no listing's address.
	NotAddressable Problem = "not an addressable kind"
	// Repeated is a field NIP-99, or the kits for price_max, gives once, given more than once.
	Repeated Problem = "given more than once"
	// Empty is a topic, a namespace or a label with an empty value, or a label with an empty mark.
	Empty Problem = "an empty value"
	// NotADate is a published_at that isn't a date in seconds.
	NotADate Problem = "not a date in seconds"
	// NotAPrice is a price that isn't an amount, a currency and perhaps a frequency.
	NotAPrice Problem = "not an amount, a currency and perhaps a frequency"
	// NotAnAmount is a price_max that isn't one amount (ParseAmount).
	NotAnAmount Problem = "not an amount"
	// NotAWord is a status that isn't a word in lowercase.
	NotAWord Problem = "not a word in lowercase"
	// NotACell is a g that isn't a geohash cell.
	NotACell Problem = "not a geohash cell"
	// NotAURL is an image that isn't an http or https URL with a host and no user.
	NotAURL Problem = "not an http or https URL"
	// NotMediaInfo is an imeta that isn't fields, each a name and a value, with one url and at most one x, and every
	// address a URL.
	NotMediaInfo Problem = "not fields each a name and a value, with one url, at most one x, and URLs for addresses"
)

// FieldError is one field of a listing that isn't as NIP-99 gives it.
type FieldError struct {
	// Field is the field: its tag's name, or "kind" for the event's kind.
	Field string
	// Problem is what is wrong with it.
	Problem Problem
}

// Errors are the fields of a listing that Read found malformed, each once, in the order the event first gives them.
type Errors []FieldError

// Error renders each field and its problem, and nothing the field holds.
func (e Errors) Error() string {
	parts := make([]string, len(e))
	for index, f := range e {
		parts[index] = f.Field + ": " + string(f.Problem)
	}
	return "nip99: " + strings.Join(parts, "; ")
}

// Of is the problem with field, a tag's name or "kind", and false when field read well.
func (e Errors) Of(field string) (Problem, bool) {
	for _, f := range e {
		if f.Field == field {
			return f.Problem, true
		}
	}
	return "", false
}
