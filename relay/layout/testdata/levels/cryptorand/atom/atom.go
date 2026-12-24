// Package atom draws on the system's randomness.
//
// Level: atom.
package atom

import "crypto/rand"

// Token draws a token.
func Token() string { return rand.Text() }
