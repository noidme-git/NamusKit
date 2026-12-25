package ratelimit

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/binary"
	"encoding/hex"
	"fmt"
	"io"
)

// saltSize is the bytes of randomness a keyer's salt holds.
const saltSize = 32

// idSize is the bytes of a keyed hash a key's ID keeps: 128 bits, too many to meet by chance.
const idSize = 16

// Keyer makes keys whose IDs are keyed hashes, so a table holds no address or public key in clear: each ID is
// HMAC-SHA-256 of the scope and the ID under a salt drawn once, when the keyer is made, cut to 128 bits and written
// in hex. Equal inputs give equal keys for as long as the keyer lasts, and a keyer made at the next start gives
// others. NewKeyer makes one; the zero Keyer has no salt, and its Key panics. A Keyer prints as its type's name,
// never its salt.
type Keyer struct {
	salt []byte
}

// NewKeyer makes a keyer with a salt read from random, such as crypto/rand's Reader. It fails when random runs out
// before a whole salt.
func NewKeyer(random io.Reader) (Keyer, error) {
	salt := make([]byte, saltSize)
	if _, err := io.ReadFull(random, salt); err != nil {
		return Keyer{}, fmt.Errorf("ratelimit: reading a keyer's salt: %w", err)
	}
	return Keyer{salt: salt}, nil
}

// Key is the key of class and scope for id, with the keyed hash of the scope and id as its ID.
func (k Keyer) Key(class Class, scope Scope, id string) Key {
	if len(k.salt) == 0 {
		panic("ratelimit: a Keyer is made by NewKeyer")
	}
	mac := hmac.New(sha256.New, k.salt)
	mac.Write(binary.BigEndian.AppendUint64(nil, uint64(len(scope))))
	mac.Write([]byte(scope))
	mac.Write([]byte(id))
	return Key{Class: class, Scope: scope, ID: hex.EncodeToString(mac.Sum(nil)[:idSize])}
}

// Format prints the keyer as its type's name with every verb, so no log line holds its salt.
func (k Keyer) Format(state fmt.State, verb rune) {
	_, _ = io.WriteString(state, "ratelimit.Keyer")
}
