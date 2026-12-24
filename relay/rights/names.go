package rights

import "encoding/hex"

// isPlainName reports whether text is 1 to 128 ASCII letters, digits, and - _ . or :: a name that can't carry an
// address, a contact or a message by mistake.
func isPlainName(text string) bool {
	if len(text) == 0 || len(text) > 128 {
		return false
	}
	for _, c := range []byte(text) {
		isLetter := c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z'
		if !isLetter && (c < '0' || c > '9') && c != '-' && c != '_' && c != '.' && c != ':' {
			return false
		}
	}
	return true
}

// isKey reports whether text is a public key as Nostr writes one: 64 lowercase hex digits.
func isKey(text string) bool {
	_, isHex := lowercaseHex(text, 32)
	return isHex
}

// lowercaseHex is the size bytes text writes as lowercase hex digits, and whether it writes exactly that.
func lowercaseHex(text string, size int) ([]byte, bool) {
	if len(text) != 2*size {
		return nil, false
	}
	for _, c := range []byte(text) {
		if (c < '0' || c > '9') && (c < 'a' || c > 'f') {
			return nil, false
		}
	}
	data, err := hex.DecodeString(text)
	return data, err == nil
}
