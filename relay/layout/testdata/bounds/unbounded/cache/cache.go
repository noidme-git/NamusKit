// Package cache keeps what it's sent in maps that nothing bounds.
//
// Level: organism.
package cache

import (
	"sync"

	vocabulary "example.com/fixture/words"
)

// cache keeps what it's sent.
type cache struct {
	lock sync.Mutex

	entries     map[string]string
	byName      table
	said        vocabulary.Words
	shared      *map[string]int
	left, right map[int]int
	// Bound: kept small.
	small map[string]bool
	// Bound: the oldest go first, as TestCacheForgets shows.
	tested map[string]bool
	nested struct {
		// inner has no note, and its struct no doc.
		inner map[string]int
	}
	// Bound: the oldest go first, as TestCacheEvicts shows.
	evicted map[string]int
}

// table is a map of the package's own.
type table map[string]int

// holder embeds a map of the package's own.
type holder struct {
	table
}

// pair holds two maps.
//
// Bound: kept small.
type pair struct {
	first  map[string]int
	second map[string]int
	count  int
}
