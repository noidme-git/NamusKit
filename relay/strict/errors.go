package strict

import "strings"

// Problem says what is wrong at one place in a document.
type Problem string

const (
	// UnknownKey is a key the target type has no field for.
	UnknownKey Problem = "unknown key"
	// KeyInAnotherCase is a key that names a field only in another case, or with a letter Unicode folds to one of
	// the field's, such as the Kelvin sign for a k. encoding/json would take it.
	KeyInAnotherCase Problem = "key in another case"
	// DuplicateKey is a key given twice in one object, at any depth, even where any key may go.
	DuplicateKey Problem = "key given twice"
	// MissingVersion is a file whose top-level object has no "v", its format's version.
	MissingVersion Problem = `no "v"`
	// WrongType is a value of another JSON type than its field holds, such as a string for a number or null for a
	// string, or an array of another length than its field's.
	WrongType Problem = "wrong type"
	// BadNumber is a number its field can't hold: a fraction or an exponent where an integer belongs, or a number
	// out of the field's range.
	BadNumber Problem = "number its field can't hold"
	// ValueRefused is a value its own type refuses: one that decodes itself, or bytes that aren't base64.
	ValueRefused Problem = "value refused"
	// TrailingData is anything after the document's one value.
	TrailingData Problem = "data after the value"
	// Syntax is a document that stops being JSON. Nothing after that place is read.
	Syntax Problem = "not JSON"
	// TooDeep is an array or an object inside 128 others, counted from the document's top, which is as deep as
	// strict reads. Nothing after that place is read, so a document can't make reading it cost more by nesting
	// deeper. A value that decodes itself is first read whole by encoding/json, which refuses one nested past its own
	// limit of 10,000 levels as Syntax.
	TooDeep Problem = "nested too deep"
)

// Error renders the problem. A type that decodes itself may return one, or wrap one, to name what's wrong with its
// value; or return an Errors, as one that reads its value with Decode does.
func (p Problem) Error() string {
	return string(p)
}

// Error is one refusal: where in the document, as a JSON path such as $.rules[2].kind, and what's wrong there. A
// path names the document's keys, quoted and escaped where they aren't plain words and shortened where they're
// long, but never its values, nor a key an Option refused.
type Error struct {
	Path    string
	Problem Problem
}

// Error renders the refusal as "path: problem".
func (e Error) Error() string {
	return e.Path + ": " + string(e.Problem)
}

// Errors is every refusal in a document, in the order the document gives them.
type Errors []Error

// Error renders the refusals on one line, separated by semicolons.
func (e Errors) Error() string {
	parts := make([]string, len(e))
	for index, refusal := range e {
		parts[index] = refusal.Error()
	}
	return strings.Join(parts, "; ")
}
