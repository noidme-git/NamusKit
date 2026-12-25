// Package atom keeps state of its own.
//
// Level: atom.
package atom

import "errors"

// errTooLong is a line longer than the package reads.
var errTooLong = errors.New("a line longer than the package reads")

var (
	count         int
	first, second string
)
