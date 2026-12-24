// Package organism may draw from the shared source.
//
// Level: organism.
package organism

import "math/rand/v2"

// Pick draws from the shared source.
func Pick(n int) int { return rand.IntN(n) }
