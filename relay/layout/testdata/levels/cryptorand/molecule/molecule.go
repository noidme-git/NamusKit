// Package molecule imports the system's randomness for its effect alone, and reads random bytes it was given.
//
// Level: molecule.
package molecule

import (
	_ "crypto/rand"
	"io"
)

// Fill reads random bytes from the reader it was given.
func Fill(random io.Reader, b []byte) error {
	_, err := io.ReadFull(random, b)
	return err
}
