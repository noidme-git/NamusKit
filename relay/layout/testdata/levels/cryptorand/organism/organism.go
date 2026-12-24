// Package organism owns the system's randomness.
//
// Level: organism.
package organism

import "crypto/rand"

// Token draws a token.
func Token() string { return rand.Text() }
