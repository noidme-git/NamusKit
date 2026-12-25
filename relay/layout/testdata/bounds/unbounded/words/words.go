// Package words gives a map type the stores take, and keeps a map of its own, which isn't an organism's.
//
// Level: molecule.
package words

// Words are words by their names.
type Words map[string]string

// book keeps words, at a level the rule leaves alone.
type book struct {
	pages map[int]Words
}
