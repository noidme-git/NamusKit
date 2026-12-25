// Package molecule is a fixture molecule: it composes atoms and takes the time as a value.
//
// Level: molecule.
package molecule

import (
	"time"

	"example.com/fixture/atom"
)

// Next asks the clock it was given.
func Next(now func() time.Time) time.Time { return now().Add(atom.Window(time.Second)) }
