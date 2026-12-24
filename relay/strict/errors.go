package strict

import (
	"slices"
	"strings"
)

// Problem says what is wrong at one place in a document.
type Problem string

const (
	// UnknownKey is a key the target type has no field for.
	UnknownKey Problem = "unknown key"
	// KeyInAnotherCase is a key that names a field only in another case, or with a letter Unicode folds to one of
	// the field's, such as the Kelvin sign for a k. encoding/json would take it.
	KeyInAnotherCase Problem = "key in another case"
	// DuplicateKey is a key given twice in one object, at any depth, even where any key may go; and in a map, a key
	// the map holds as one it holds already: one integer written two ways, as 1 and 01, or two texts the key type's
	// own decoder reads as one key, as one that takes a day's name in any case reads Mon and mon.
	DuplicateKey Problem = "key given twice"
	// MissingVersion is a file whose top-level object has no "v", its format's version.
	MissingVersion Problem = `no "v"`
	// WrongType is a value of another JSON type than its field holds, such as a string for a number or null for a
	// string, or an array of another length than its field's; an object for a map whose keys encoding/json can't
	// read; or a key that isn't a number where a map's keys are integers.
	WrongType Problem = "wrong type"
	// BadNumber is a number its field can't hold: a fraction or an exponent where an integer belongs, or a number
	// out of the field's range. A map's integer key is checked as a number value is.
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
	// TooManyRefusals is a document that breaks more rules than an Errors gives: after MaximumRefusals refusals, it
	// stands at the place of the next, and nothing after that place is read, so a document can't make its refusals
	// cost more by breaking more rules. A caller that checks a document's values through a Collector stops there too.
	TooManyRefusals Problem = "too many refusals"
)

// The bounds on an Errors, whatever the document: so a refusal's text stays a few kilobytes, however many rules a
// document breaks and however deep and long its keys are.
const (
	// MaximumRefusals is how many refusals an Errors gives before TooManyRefusals, its last.
	MaximumRefusals = 16
	// LongestPath is how many bytes a refusal's path takes at most. A longer path keeps its first step and as many of
	// its last as fit, with … for the steps between, as in $.rules…[3].kind.
	LongestPath = 512
)

// Error renders the problem. A type that decodes itself may return one, or wrap one, to name what's wrong with its
// value; or return an Errors, as one that reads its value with Decode does.
func (p Problem) Error() string {
	return string(p)
}

// Error is one refusal: where in the document, as a JSON path such as $.rules[2].kind, and what's wrong there. A
// path names the document's keys, quoted and escaped where they aren't plain words and shortened where they're
// long, but never its values, nor a key an Option refused; and it takes at most LongestPath bytes.
type Error struct {
	Path    string
	Problem Problem
}

// Error renders the refusal as "path: problem".
func (e Error) Error() string {
	return e.Path + ": " + string(e.Problem)
}

// Errors is a document's refusals, in the order the document gives them: every one, up to MaximumRefusals, and then
// TooManyRefusals where the next one is.
type Errors []Error

// Error renders the refusals on one line, separated by semicolons.
func (e Errors) Error() string {
	parts := make([]string, len(e))
	for index, refusal := range e {
		parts[index] = refusal.Error()
	}
	return strings.Join(parts, "; ")
}

// Collector gathers a document's refusals into an Errors within its bounds: at most MaximumRefusals, then
// TooManyRefusals at the place of the next, after which it takes no more; and each path within LongestPath bytes.
// Decode gathers its own refusals with one, and a caller that checks the values Decode read gathers its own with
// another, so its refusals keep the same bounds. Its zero value is empty and ready.
type Collector struct {
	refusals Errors
}

// Refuse records problem at path, a JSON path as an Error gives one, such as $.tags[3]. A path longer than
// LongestPath is shortened as strict shortens its own: its first step, …, and as many of its last as fit. Once the
// collector holds MaximumRefusals, it records TooManyRefusals in problem's place; then, or once it has recorded
// TooManyRefusals given as problem, as an Errors that stopped there gives it, it is full and records nothing more.
func (c *Collector) Refuse(path string, problem Problem) {
	if c.IsFull() {
		return
	}
	if len(path) > LongestPath {
		path = fitted(stepsOf(path))
	}
	if len(c.refusals) == MaximumRefusals {
		problem = TooManyRefusals
	}
	c.refusals = append(c.refusals, Error{Path: path, Problem: problem})
}

// IsFull reports whether the collector takes no more refusals: a caller stops checking then, as Decode stops reading.
func (c *Collector) IsFull() bool {
	return len(c.refusals) > 0 && c.refusals[len(c.refusals)-1].Problem == TooManyRefusals
}

// Err returns the refusals recorded, as an Errors, or nil when there are none.
func (c *Collector) Err() error {
	if len(c.refusals) == 0 {
		return nil
	}
	return slices.Clip(c.refusals)
}
