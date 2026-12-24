// Package molecule draws from the program's shared random source, called and taken as a value.
//
// Level: molecule.
package molecule

import random "math/rand/v2"

// Pick draws from the shared source.
func Pick(n int) int { return random.IntN(n) }

// Draw gives the shared source as a value.
func Draw() func() uint64 { return random.Uint64 }

// Mix shuffles with the shared source.
func Mix(s []int) { random.Shuffle(len(s), func(i, j int) { s[i], s[j] = s[j], s[i] }) }

// Own draws from a source of its own, which is allowed.
func Own(r *random.Rand) int { return r.IntN(6) }
