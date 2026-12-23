// Package dotted imports time with a dot, so its clock reads have no package name to find.
//
// Level: molecule.
package dotted

import . "time"

// Stamp reads the clock.
func Stamp() Time { return Now() }
