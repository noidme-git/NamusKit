// Package fold imports two packages no grant gives it; only its test imports the one its grant gives it.
package fold

import (
	_ "github.com/decred/dcrd/dcrec/secp256k1/v4"
	_ "golang.org/x/text/transform"
)
