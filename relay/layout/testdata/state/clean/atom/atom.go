// Package atom keeps no state of its own: its refusals are constants, and a variable sits in a function.
//
// Level: atom.
package atom

// Error is a refusal of the package's.
type Error string

// Error renders the refusal.
func (e Error) Error() string { return string(e) }

// ErrTooLong is a line longer than the package reads.
const ErrTooLong Error = "a line longer than the package reads"

// The blank identifier holds nothing: this only checks that Error is an error.
var _ error = ErrTooLong

// Count counts to n in a variable of its own.
func Count(n int) int {
	var total int
	for range n {
		total++
	}
	return total
}
