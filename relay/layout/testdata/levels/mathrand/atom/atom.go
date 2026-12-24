// Package atom makes its own random sources from seeds it was given, and names their types.
//
// Level: atom.
package atom

import "math/rand/v2"

// Sources makes a source of each kind from a seed.
func Sources(seed [32]byte, a, b uint64) (*rand.Rand, *rand.ChaCha8, *rand.PCG, rand.Source) {
	pcg := rand.NewPCG(a, b)
	return rand.New(pcg), rand.NewChaCha8(seed), pcg, pcg
}

// Skewed makes a Zipf distribution over a source it was given.
func Skewed(r *rand.Rand) *rand.Zipf { return rand.NewZipf(r, 2, 1, 10) }
