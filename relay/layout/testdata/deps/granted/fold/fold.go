// Package fold imports the package its grant gives it, and two that no grant gives it.
package fold

import (
	_ "github.com/decred/dcrd/dcrec/secp256k1/v4"
	_ "golang.org/x/text/transform"
	_ "golang.org/x/text/unicode/norm"
)
