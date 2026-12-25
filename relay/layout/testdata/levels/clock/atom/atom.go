// Package atom reads the clock.
//
// Level: atom.
package atom

import "time"

// Stamp reads the clock.
func Stamp() time.Time { return time.Now() }
