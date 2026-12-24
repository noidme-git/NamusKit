package sealed

import (
	"bytes"
	"crypto/aes"
	"crypto/cipher"
	"crypto/ecdh"
	"crypto/hpke"
	"crypto/rand"
	"encoding/hex"
	"strconv"
	"time"

	"github.com/noidme-git/NamusKit/relay/keyfile"
)

// The suite Offline objects are sealed with: HPKE (RFC 9180) in its base mode, DHKEM(X25519, HKDF-SHA256),
// HKDF-SHA256 and AES-256-GCM.
func recordKEM() hpke.KEM   { return hpke.DHKEM(ecdh.X25519()) }
func recordKDF() hpke.KDF   { return hpke.HKDFSHA256() }
func recordAEAD() hpke.AEAD { return hpke.AES256GCM() }

// OpenRecord opens a record Record gave out, with the private half of the evidence key it was sealed to, which its
// file holds as 64 hex digits and a newline. It runs where that key is, off the server. It refuses a key that isn't
// one (ErrKey), and gives no bytes for a record that doesn't open with it (ErrAuthentication): another key's, or one
// whose reference, kind, time or bytes changed.
func OpenRecord(key keyfile.Key, r Record) ([]byte, error) {
	raw, err := keyBytes(key)
	defer clear(raw)
	if err != nil {
		return nil, err
	}
	private, err := recordKEM().NewPrivateKey(raw)
	if err != nil {
		return nil, ErrKey
	}
	data, err := hpke.Open(private, recordKDF(), recordAEAD(), recordInfo(r), r.Sealed)
	if err != nil {
		return nil, ErrAuthentication
	}
	return data, nil
}

// sealRecord seals data to the evidence key as r's bytes, bound to r's reference, kind and time.
func sealRecord(evidence hpke.PublicKey, r Record, data []byte) ([]byte, error) {
	return hpke.Seal(evidence, recordKDF(), recordAEAD(), recordInfo(r), data)
}

// recordInfo is what a record's sealed bytes are bound to: its reference, its kind and the second it was put, so
// they open as no other record's.
func recordInfo(r Record) []byte {
	return []byte("sealed record\x00" + string(r.Ref) + "\x00" + r.Kind + "\x00" + strconv.FormatInt(r.At.Unix(), 10))
}

// evidencePublicKey reads an evidence key's public half: nil for none, and ErrKey for bytes that aren't an X25519
// public key's.
func evidencePublicKey(public []byte) (hpke.PublicKey, error) {
	if public == nil {
		return nil, nil
	}
	key, err := recordKEM().NewPublicKey(public)
	if err != nil {
		return nil, ErrKey
	}
	return key, nil
}

// masterAEAD is AES-256-GCM under the master key: nil for the zero Key, and ErrKey for a file that doesn't hold one.
func masterAEAD(key keyfile.Key) (cipher.AEAD, error) {
	if key.Bytes() == nil {
		return nil, nil
	}
	raw, err := keyBytes(key)
	defer clear(raw)
	if err != nil {
		return nil, err
	}
	return newAEAD(raw)
}

// keyBytes is the 32 bytes a key file holds as 64 hex digits and a newline, or ErrKey, which never quotes them.
func keyBytes(key keyfile.Key) ([]byte, error) {
	held := key.Bytes()
	defer clear(held)
	digits := bytes.TrimSuffix(held, []byte("\n"))
	raw := make([]byte, 32)
	if n, err := hex.Decode(raw, digits); err != nil || n != 32 || len(digits) != 64 {
		clear(raw)
		return nil, ErrKey
	}
	return raw, nil
}

// newAEAD is AES-256-GCM under a 32-byte key.
func newAEAD(key []byte) (cipher.AEAD, error) {
	block, err := aes.NewCipher(key)
	if err != nil {
		return nil, err
	}
	return cipher.NewGCM(block)
}

// seal seals plaintext with aead under a random nonce, bound to data: the nonce, then the sealed bytes.
func seal(aead cipher.AEAD, plaintext, data []byte) []byte {
	nonce := randomBytes(aead.NonceSize())
	return aead.Seal(nonce, nonce, plaintext, data)
}

// open opens what seal sealed with aead, bound to data, or returns ErrAuthentication and no bytes.
func open(aead cipher.AEAD, sealedBytes, data []byte) ([]byte, error) {
	size := aead.NonceSize()
	if len(sealedBytes) < size {
		return nil, ErrAuthentication
	}
	plaintext, err := aead.Open(nil, sealedBytes[:size], sealedBytes[size:], data)
	if err != nil {
		return nil, ErrAuthentication
	}
	return plaintext, nil
}

// objectData is what an Online object's sealed bytes are bound to: its reference and kind, so they open as no other
// object's.
func objectData(ref Ref, kind string) []byte {
	return []byte("sealed object\x00" + string(ref) + "\x00" + kind)
}

// keyData is what an Online object's wrapped data key is bound to: its reference, so it unwraps as no other's.
func keyData(ref Ref) []byte {
	return []byte("sealed data key\x00" + string(ref))
}

// newRef is a new object's reference: 16 random bytes as 32 lowercase hex digits.
func newRef() Ref {
	return Ref(hex.EncodeToString(randomBytes(16)))
}

// randomBytes is n random bytes from the system's secure source, which never fails.
func randomBytes(n int) []byte {
	b := make([]byte, n)
	rand.Read(b)
	return b
}

// roundUp is t, rounded up to a whole second, as the index keeps it, so a retention never ends early.
func roundUp(t time.Time) time.Time {
	whole := t.Truncate(time.Second)
	if whole.Before(t) {
		whole = whole.Add(time.Second)
	}
	return whole.UTC()
}

// isRef reports whether r is a reference the store makes: 32 lowercase hex digits.
func isRef(r Ref) bool {
	if len(r) != 32 {
		return false
	}
	for _, c := range []byte(r) {
		if (c < '0' || c > '9') && (c < 'a' || c > 'f') {
			return false
		}
	}
	return true
}

// isName reports whether text is 1 to most ASCII letters, digits, and - _ or ., so it names a kind and can carry
// nothing else.
func isName(text string, most int) bool {
	if len(text) == 0 || len(text) > most {
		return false
	}
	for _, c := range []byte(text) {
		isLetter := c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z'
		if !isLetter && (c < '0' || c > '9') && c != '-' && c != '_' && c != '.' {
			return false
		}
	}
	return true
}
