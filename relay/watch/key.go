package watch

import (
	"crypto/sha256"
	"encoding/base64"
	"unicode/utf8"
)

// Key is what a matcher keeps a watch under: its owner and its ID. Each key's watches are apart from every other
// key's, so a request reaches only the watches of the key that signs it: another key can't replace or delete them, nor
// tell that they're there, and a device names its watches as it likes, as their IDs only differ among its own.
type Key struct {
	// Owner is the watch's owner: the public key that signs the NIP-98 credentials (package httpauth) of the
	// requests that put and delete it, as Verify's event gives it: 64 lowercase hex digits.
	Owner string
	// ID is the watch's ID, its device's own: 1 to MaxIDBytes bytes of UTF-8.
	ID string
}

// MaxIDBytes is the longest ID a watch may have, in bytes: 128, as for every identifier a device sends.
const MaxIDBytes = 128

// ErrKey is a key Check refuses.
const ErrKey Error = "watch: not a watch's key"

// Check refuses, with ErrKey, an owner that isn't 64 lowercase hex digits and an ID that isn't 1 to MaxIDBytes bytes
// of UTF-8: bytes that are no UTF-8 character would be written back, in JSON, as another ID.
func (k Key) Check() error {
	if !isPublicKey(k.Owner) || k.ID == "" || len(k.ID) > MaxIDBytes || !utf8.ValidString(k.ID) {
		return ErrKey
	}
	return nil
}

// isPublicKey reports whether text is a public key as Nostr writes it: 64 lowercase hex digits.
func isPublicKey(text string) bool {
	if len(text) != 64 {
		return false
	}
	for _, c := range []byte(text) {
		if (c < '0' || c > '9') && (c < 'a' || c > 'f') {
			return false
		}
	}
	return true
}

// alertIDBytes is how many bytes of the SHA-256 of a watch's ID its alert ID holds: 128 bits, which no two IDs share
// by chance.
const alertIDBytes = 16

// AlertID is how an alert names the watch with ID id: the first 16 bytes of the SHA-256 of the ID's bytes, in base64url
// without padding (RFC 4648, section 5), 22 characters. A push format's ID value takes it whatever the ID holds, and it
// carries no word of the ID's: the device finds the watch an alert names by the same digest of each of its own IDs.
func AlertID(id string) string {
	sum := sha256.Sum256([]byte(id))
	return base64.RawURLEncoding.EncodeToString(sum[:alertIDBytes])
}
