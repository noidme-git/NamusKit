// Package seal imports the packages its grants give it, their modules' other packages, and another grant's package.
package seal

import (
	_ "github.com/decred/dcrd/dcrec/secp256k1/v4"
	_ "github.com/decred/dcrd/dcrec/secp256k1/v4/ecdsa"
	_ "github.com/decred/dcrd/dcrec/secp256k1/v4/schnorr"
	_ "golang.org/x/crypto/chacha20"
	_ "golang.org/x/crypto/chacha20poly1305"
	_ "golang.org/x/text/unicode/norm"
)
