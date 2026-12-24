// Package seal imports the package its grant gives it, the module's other packages, and another grant's package.
package seal

import (
	_ "github.com/decred/dcrd/dcrec/secp256k1/v4"
	_ "github.com/decred/dcrd/dcrec/secp256k1/v4/ecdsa"
	_ "github.com/decred/dcrd/dcrec/secp256k1/v4/schnorr"
	_ "golang.org/x/text/unicode/norm"
)
