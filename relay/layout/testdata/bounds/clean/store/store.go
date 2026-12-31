// Package store keeps what it's sent in maps, each with a note that says what bounds it.
//
// Level: organism.
package store

import (
	"sync"

	vocabulary "example.com/fixture/words"
)

// store keeps what it's sent.
type store struct {
	lock sync.Mutex

	// Bound: fixed, the names its options give as it starts.
	names map[string]int
	// Bound: Options.MaxEntries, the oldest going first, as TestTheStoreEvictsItsOldest shows.
	entries map[string]string
	said    vocabulary.Words // Bound: fixed, the words its options give.
	// The rows it keeps, by name.
	//
	// Bound: Options.MaxRows, past which it refuses a row, as TestTheStoreRefusesPastItsRows and
	// TestTheStoreEvictsItsOldest show.
	rows   table
	counts []int
}

// table is a map of the package's own.
type table map[string]int

// pair holds two maps.
//
// Bound: two entries for each request going, as TestTheStoreRefusesPastItsRows shows.
type pair struct {
	first  map[string]int
	second *map[string]int
}
