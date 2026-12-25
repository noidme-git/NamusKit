// Package nostr imports the granted packages without a grant of its own.
package nostr

import (
	_ "github.com/decred/dcrd/dcrec/secp256k1/v4"
	_ "golang.org/x/crypto/chacha20"
	_ "golang.org/x/text/unicode/norm"
)
