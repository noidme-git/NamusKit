// Package dotted imports math/rand/v2 with a dot, so its draws have no package name to find.
//
// Level: molecule.
package dotted

import . "math/rand/v2"

// Pick draws from the shared source.
func Pick(n int) int { return IntN(n) }
