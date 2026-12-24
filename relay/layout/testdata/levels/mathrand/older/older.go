// Package older draws from math/rand's shared source, and makes a seeded source of its own.
//
// Level: atom.
package older

import "math/rand"

// Pick draws from the shared source.
func Pick(n int) int { return rand.Intn(n) }

// Seeded makes a source of its own from a seed.
func Seeded(seed int64) *rand.Rand { return rand.New(rand.NewSource(seed)) }
