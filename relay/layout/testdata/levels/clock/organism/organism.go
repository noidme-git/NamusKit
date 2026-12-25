// Package organism owns the clock.
//
// Level: organism.
package organism

import "time"

// Stamp reads the clock.
func Stamp() time.Time { return time.Now() }
