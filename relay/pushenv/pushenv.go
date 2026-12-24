// Package pushenv is a push relay's request format, from the side that sends requests: it seals a request to the
// relay's key, and opens the relay's answer to it. A service that sends pushes through a push relay, such as one that
// tells a person a saved search has a match, seals each request with an Envelope and posts its Body.
//
// Every request is RequestSize bytes and every answer AnswerSize, whatever they carry, so nothing on the way learns
// more than that a request went and an answer came:
//
//	request  version (1) | key ID (1) | encapsulated key (32) | ciphertext and tag (6,110)   6,144 bytes
//	         HPKE (RFC 9180) base mode: DHKEM(X25519, HKDF-SHA256), HKDF-SHA256, ChaCha20-Poly1305
//	         info: the request label; associated data: the first two bytes
//	         inside: the JSON's length (2, big-endian) | the JSON | zeros                     6,094 bytes
//	answer   nonce (12) | AES-256-GCM ciphertext and tag (244)                               256 bytes
//	         key: the request's HPKE context's 32-byte export for the answer label
//	         associated data: the request ID's 16 bytes
//	         inside: the JSON's length (2, big-endian) | the JSON | zeros                     228 bytes
//
// Only the sender that sealed a request can open its answer, and only as the answer to that request. The labels come
// from the relay's configuration, and have no default: what's sealed under one relay's labels never opens under
// another's, so two relays, or two versions of one, can't be confused.
//
// Each request seals with a fresh encapsulated key, which crypto/hpke draws from the system's secure source: it takes
// no reader, so a test that needs the same bytes on every run sets testing/cryptotest.SetGlobalRandom. The randomness
// a caller gives is for its request IDs, which NewRequestID reads. The JSON inside, and the request ID it carries, are
// the caller's: this package seals bytes, and reads nothing in them.
//
// It works on values only: no I/O, no clock and no logging.
//
// Level: molecule.
package pushenv

import (
	"bytes"
	"crypto/aes"
	"crypto/cipher"
	"crypto/ecdh"
	"crypto/hpke"
	"encoding/binary"
	"fmt"
	"io"
)

// The format's sizes.
const (
	// Version is the format's version, the first byte of every request.
	Version = 1
	// RequestSize is the size of every request.
	RequestSize = 6144
	// AnswerSize is the size of every answer.
	AnswerSize = 256
	// MaxRequestJSON is the most JSON a request carries: 6,092 bytes.
	MaxRequestJSON = requestPlainSize - lengthSize
	// MaxAnswerJSON is the most JSON an answer carries: 226 bytes.
	MaxAnswerJSON = answerPlainSize - lengthSize
)

const (
	headerSize       = 2  // the version and the key ID: the request's associated data
	encapsulatedSize = 32 // an X25519 key
	tagSize          = 16
	nonceSize        = 12
	lengthSize       = 2
	answerKeySize    = 32
	requestPlainSize = RequestSize - headerSize - encapsulatedSize - tagSize // 6,094
	answerPlainSize  = AnswerSize - nonceSize - tagSize                      // 228
)

// Error is a refusal of the package's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

const (
	// ErrLabels is labels with one left empty: each comes from the relay's configuration.
	ErrLabels Error = "pushenv: a label left empty"
	// ErrTooLarge is a request's JSON longer than MaxRequestJSON.
	ErrTooLarge Error = "pushenv: a request longer than the format holds"
	// ErrServerKey is a relay key no request seals to: one with which X25519 agrees no secret.
	ErrServerKey Error = "pushenv: a server key no request seals to"
	// ErrAnswer is bytes that aren't the answer to a request: of another size, sealed under another key or for
	// another request, changed on the way, or padded with anything but zeros. It says no more, on purpose.
	ErrAnswer Error = "pushenv: not the answer to this request"
)

// Labels are the labels a relay's format is bound to, from its configuration.
type Labels struct {
	// Request is the HPKE info every request is sealed with.
	Request []byte
	// Answer is the exporter context of the 32-byte key each request's answer is sealed with.
	Answer []byte
}

// ServerKey is a key of the relay's that requests seal to: its ID, which a request names in its second byte, and its
// X25519 public key.
type ServerKey struct {
	// ID is the key's ID, as the relay names it.
	ID byte
	// Key is the X25519 public key, 32 bytes.
	Key [32]byte
}

// RequestID is a request's ID, which its answer is bound to: 16 bytes, fresh for each push a sender makes. A request
// sent again for the same push keeps it, so the relay can tell.
type RequestID [16]byte

// NewRequestID reads a fresh request ID from random, and returns random's error if it can't read 16 bytes.
func NewRequestID(random io.Reader) (RequestID, error) {
	var id RequestID
	if _, err := io.ReadFull(random, id[:]); err != nil {
		return RequestID{}, fmt.Errorf("pushenv: a request ID: %w", err)
	}
	return id, nil
}

// Envelope seals requests to one relay, under its labels. Make one with New.
type Envelope struct {
	labels Labels
}

// New makes an envelope for a relay with the labels given, which it copies. It returns ErrLabels when one is empty.
func New(labels Labels) (Envelope, error) {
	if len(labels.Request) == 0 || len(labels.Answer) == 0 {
		return Envelope{}, ErrLabels
	}
	return Envelope{Labels{Request: bytes.Clone(labels.Request), Answer: bytes.Clone(labels.Answer)}}, nil
}

// Sealed is a request sealed and ready to post, with what opens its answer.
type Sealed struct {
	// Body is the bytes to post: exactly RequestSize.
	Body []byte
	// ID is the request's ID, which its answer is bound to.
	ID RequestID
	// answerKey is the key the request's HPKE context exported for its answer.
	answerKey [answerKeySize]byte
}

// Seal seals a request's JSON, at most MaxRequestJSON bytes, under id, to the relay's key, with a fresh encapsulated
// key each time: a request sent again under the same ID gets a new seal. It returns ErrTooLarge for JSON too long and
// ErrServerKey for a key it can't seal to.
func (e Envelope) Seal(json []byte, id RequestID, key ServerKey) (Sealed, error) {
	if len(json) > MaxRequestJSON {
		return Sealed{}, ErrTooLarge
	}
	public, err := hpke.DHKEM(ecdh.X25519()).NewPublicKey(key.Key[:])
	if err != nil {
		return Sealed{}, ErrServerKey
	}
	encapsulated, sender, err := hpke.NewSender(public, hpke.HKDFSHA256(), hpke.ChaCha20Poly1305(), e.labels.Request)
	if err != nil {
		return Sealed{}, ErrServerKey
	}
	header := []byte{Version, key.ID}
	ciphertext, err := sender.Seal(header, pad(json, requestPlainSize))
	if err != nil {
		return Sealed{}, fmt.Errorf("pushenv: sealing a request: %w", err)
	}
	exported, err := sender.Export(string(e.labels.Answer), answerKeySize)
	if err != nil {
		return Sealed{}, fmt.Errorf("pushenv: the answer's key: %w", err)
	}
	body := make([]byte, 0, RequestSize)
	body = append(append(append(body, header...), encapsulated...), ciphertext...)
	if len(body) != RequestSize {
		return Sealed{}, fmt.Errorf("pushenv: a request of %d bytes, not %d", len(body), RequestSize)
	}
	return Sealed{Body: body, ID: id, answerKey: [answerKeySize]byte(exported)}, nil
}

// OpenAnswer is the JSON of answer when it's this request's sealed answer, or ErrAnswer for anything else.
func (s Sealed) OpenAnswer(answer []byte) ([]byte, error) {
	if len(answer) != AnswerSize {
		return nil, ErrAnswer
	}
	block, err := aes.NewCipher(s.answerKey[:])
	if err != nil {
		return nil, ErrAnswer
	}
	aead, err := cipher.NewGCM(block)
	if err != nil {
		return nil, ErrAnswer
	}
	plaintext, err := aead.Open(nil, answer[:nonceSize], answer[nonceSize:], s.ID[:])
	if err != nil {
		return nil, ErrAnswer
	}
	json, isPadded := unpad(plaintext)
	if !isPadded {
		return nil, ErrAnswer
	}
	return json, nil
}

// pad is json as the format carries it: its length in two bytes, big-endian, then json, then zeros up to size.
// json must fit.
func pad(json []byte, size int) []byte {
	plaintext := make([]byte, size)
	binary.BigEndian.PutUint16(plaintext, uint16(len(json)))
	copy(plaintext[lengthSize:], json)
	return plaintext
}

// unpad is the JSON in a padded inside, and reports false when its length overruns it or anything but zeros follows
// the JSON.
func unpad(plaintext []byte) ([]byte, bool) {
	if len(plaintext) < lengthSize {
		return nil, false
	}
	end := lengthSize + int(binary.BigEndian.Uint16(plaintext))
	if end > len(plaintext) {
		return nil, false
	}
	for _, b := range plaintext[end:] {
		if b != 0 {
			return nil, false
		}
	}
	return plaintext[lengthSize:end], true
}
