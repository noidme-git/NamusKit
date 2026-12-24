// Package pushenvtest is test support for the packages that send requests to a push relay: the relay's side of
// package pushenv's format, which opens a request with the relay's private key and seals the answer to it. It is
// written from the format, not from package pushenv's code, so the two check each other. Its keys are made from a
// test's own words, and no relay holds them. Only tests and other test support import it, which the layout tests
// check.
//
// Level: molecule.
// Test support.
package pushenvtest

import (
	"crypto/aes"
	"crypto/cipher"
	"crypto/ecdh"
	"crypto/hpke"
	"crypto/sha256"
	"encoding/binary"
	"io"

	"github.com/noidme-git/NamusKit/relay/pushenv"
)

// Error is a refusal of the package's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

const (
	// ErrSealed is every reason a request doesn't open: one, as a relay gives a sender, which says no more.
	ErrSealed Error = "pushenvtest: the request doesn't open"
	// ErrTooLarge is an answer's JSON longer than the format holds.
	ErrTooLarge Error = "pushenvtest: an answer longer than the format holds"
)

// Key is one of a relay's keys: its ID and its X25519 private key.
type Key struct {
	// ID is the key's ID, which a request names in its second byte.
	ID byte
	// Private is the X25519 private key.
	Private *ecdh.PrivateKey
}

// NewKey makes the relay key id from the SHA-256 of seed, so a test's keys are the same on every run.
func NewKey(id byte, seed string) Key {
	scalar := sha256.Sum256([]byte(seed))
	private, err := ecdh.X25519().NewPrivateKey(scalar[:])
	if err != nil {
		panic(err) // X25519 takes any 32 bytes
	}
	return Key{ID: id, Private: private}
}

// ServerKey is the key's public half, as a sender pins it.
func (k Key) ServerKey() pushenv.ServerKey {
	return pushenv.ServerKey{ID: k.ID, Key: [32]byte(k.Private.PublicKey().Bytes())}
}

// Relay is a push relay's keys and labels. Make one with NewRelay.
type Relay struct {
	labels pushenv.Labels
	keys   []Key
}

// NewRelay makes a relay that opens requests sealed to any of keys under labels.
func NewRelay(labels pushenv.Labels, keys ...Key) *Relay {
	return &Relay{labels: labels, keys: keys}
}

// Request is a request the relay opened: the key it was sealed to, its JSON, and the key its answer seals with.
type Request struct {
	// KeyID is the ID of the relay's key the request was sealed to.
	KeyID byte
	// JSON is the request's JSON.
	JSON []byte
	// AnswerKey is the key the request's HPKE context exports for its answer.
	AnswerKey [32]byte
}

// The format's layout, as the relay reads it.
const (
	version          = 1
	requestSize      = 6144
	headerSize       = 2
	encapsulatedSize = 32
	answerSize       = 256
	nonceSize        = 12
	tagSize          = 16
	answerPlainSize  = answerSize - nonceSize - tagSize
)

// Open opens a request's body: exactly 6,144 bytes, the format's version, a key ID the relay has, and a ciphertext
// that opens under that key and the relay's request label, with the first two bytes as associated data, to a padded
// inside. It returns ErrSealed for anything else.
func (r *Relay) Open(body []byte) (Request, error) {
	if len(body) != requestSize || body[0] != version {
		return Request{}, ErrSealed
	}
	key, found := r.key(body[1])
	if !found {
		return Request{}, ErrSealed
	}
	private, err := hpke.NewDHKEMPrivateKey(key.Private)
	if err != nil {
		return Request{}, ErrSealed
	}
	encapsulated := body[headerSize : headerSize+encapsulatedSize]
	recipient, err := hpke.NewRecipient(encapsulated, private, hpke.HKDFSHA256(), hpke.ChaCha20Poly1305(),
		r.labels.Request)
	if err != nil {
		return Request{}, ErrSealed
	}
	plaintext, err := recipient.Open(body[:headerSize], body[headerSize+encapsulatedSize:])
	if err != nil {
		return Request{}, ErrSealed
	}
	json, isPadded := unpad(plaintext)
	if !isPadded {
		return Request{}, ErrSealed
	}
	answerKey, err := recipient.Export(string(r.labels.Answer), 32)
	if err != nil {
		return Request{}, ErrSealed
	}
	return Request{KeyID: key.ID, JSON: json, AnswerKey: [32]byte(answerKey)}, nil
}

// key is the relay's key of id, if it has one.
func (r *Relay) key(id byte) (Key, bool) {
	for _, k := range r.keys {
		if k.ID == id {
			return k, true
		}
	}
	return Key{}, false
}

// SealAnswer seals json, at most 226 bytes, as the answer to the request of id: a nonce read from random, then
// AES-256-GCM's ciphertext and tag under the request's answer key, with id as associated data, 256 bytes in all.
func (q Request) SealAnswer(json []byte, id pushenv.RequestID, random io.Reader) ([]byte, error) {
	if len(json) > answerPlainSize-2 {
		return nil, ErrTooLarge
	}
	plaintext := make([]byte, answerPlainSize)
	binary.BigEndian.PutUint16(plaintext, uint16(len(json)))
	copy(plaintext[2:], json)
	block, err := aes.NewCipher(q.AnswerKey[:])
	if err != nil {
		return nil, err
	}
	aead, err := cipher.NewGCM(block)
	if err != nil {
		return nil, err
	}
	nonce := make([]byte, nonceSize, answerSize)
	if _, err := io.ReadFull(random, nonce); err != nil {
		return nil, err
	}
	return aead.Seal(nonce, nonce, plaintext, id[:]), nil
}

// unpad is the JSON in a padded inside, its length in two bytes, big-endian, then the JSON, then zeros; it reports
// false for anything else.
func unpad(plaintext []byte) ([]byte, bool) {
	if len(plaintext) < 2 {
		return nil, false
	}
	end := 2 + int(binary.BigEndian.Uint16(plaintext))
	if end > len(plaintext) {
		return nil, false
	}
	for _, b := range plaintext[end:] {
		if b != 0 {
			return nil, false
		}
	}
	return plaintext[2:end], true
}
