package seal

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"io"
	"sync"

	"github.com/decred/dcrd/dcrec/secp256k1/v4"

	"github.com/noidme-git/NamusKit/relay/strict"
)

// The problems a LocalHolder finds.
const (
	// NotASecretKey is a key that isn't one BIP-340 takes: text other than 64 hex digits, or a number that is 0 or
	// isn't below the curve's order.
	NotASecretKey strict.Problem = "not a secret key"
	// NoRandomness is a reader that can't give the 32 bytes of auxiliary randomness a signature takes. The error
	// wraps the reader's too.
	NoRandomness strict.Problem = "no randomness"
	// NoSignature is a signing BIP-340 gives up on: a nonce of 0, or a signature that doesn't verify. Neither happens
	// but by a fault, or by a chance below 2^-127.
	NoSignature strict.Problem = "no signature"
)

// LocalHolder holds one secret key in memory and signs with it. It never gives the key out: no method returns it,
// and fmt prints "seal.LocalHolder(redacted)" for it with every verb, also inside a struct that holds it. It reads
// each signature's auxiliary randomness from the reader it was made with, one signature at a time, so it's safe to
// use from several goroutines whatever the reader.
type LocalHolder struct {
	// secret gives the key, with the sign BIP-340 signs with: negated when its point's y is odd. It's a function,
	// so no reflection reaches it.
	secret    func() secp256k1.ModNScalar
	publicKey [32]byte
	random    io.Reader
	reading   sync.Mutex
}

// NewLocalHolder makes the holder of key, which is written as a key file holds it: 64 hex digits, in either case,
// with any spaces or newlines before and after. It returns NotASecretKey for a key that isn't one, and never quotes
// the key in an error. random gives each signature's auxiliary randomness: crypto/rand's Reader in a command, a
// fixed reader in a test.
//
// Reading the key's text isn't constant time; it happens once, as the holder is made. Everything the holder does
// with the key afterwards is.
func NewLocalHolder(key []byte, random io.Reader) (*LocalHolder, error) {
	var raw [32]byte
	defer clear(raw[:])
	text := bytes.TrimSpace(key)
	if len(text) != 2*len(raw) {
		return nil, NotASecretKey
	}
	if _, err := hex.Decode(raw[:], text); err != nil {
		return nil, NotASecretKey
	}
	var scalar secp256k1.ModNScalar
	if overflow := scalar.SetBytes(&raw); overflow != 0 || scalar.IsZero() {
		return nil, NotASecretKey
	}
	x, y := scalarBaseMult(&scalar).affine()
	negateIf(int(y.IsOddBit()), &scalar)
	holder := &LocalHolder{secret: func() secp256k1.ModNScalar { return scalar }, random: random}
	x.PutBytes(&holder.publicKey)
	return holder, nil
}

// PublicKey is the holder's public key, the x coordinate BIP-340 signs with, as 64 lowercase hex digits.
func (h *LocalHolder) PublicKey() string {
	return hex.EncodeToString(h.publicKey[:])
}

// Format writes "seal.LocalHolder(redacted)" whatever the verb, so nothing the holder keeps prints through fmt.
func (h *LocalHolder) Format(f fmt.State, verb rune) {
	io.WriteString(f, "seal.LocalHolder(redacted)")
}

// auxiliary reads one signature's 32 bytes of auxiliary randomness.
func (h *LocalHolder) auxiliary() ([32]byte, error) {
	var aux [32]byte
	h.reading.Lock()
	defer h.reading.Unlock()
	if _, err := io.ReadFull(h.random, aux[:]); err != nil {
		return aux, fmt.Errorf("%w: %w", NoRandomness, err)
	}
	return aux, nil
}

// signMessage is BIP-340's signature of message, of any length, step by step as BIP-340's Sign gives it, with the
// key's sign already chosen and the auxiliary randomness read from the holder's reader. Every step that touches the
// key or the nonce takes the same time whatever they are.
func (h *LocalHolder) signMessage(message []byte) ([]byte, error) {
	aux, err := h.auxiliary()
	if err != nil {
		return nil, err
	}
	secret := h.secret()
	defer secret.Zero()
	masked := secret.Bytes()
	defer clear(masked[:])
	auxHash := taggedHash("BIP0340/aux", aux[:])
	for index := range masked {
		masked[index] ^= auxHash[index]
	}
	var nonce secp256k1.ModNScalar
	nonceHash := taggedHash("BIP0340/nonce", masked[:], h.publicKey[:], message)
	nonce.SetBytes(&nonceHash)
	if nonce.IsZero() {
		return nil, NoSignature
	}
	commitmentX, commitmentY := scalarBaseMult(&nonce).affine()
	negateIf(int(commitmentY.IsOddBit()), &nonce)
	r := commitmentX.Bytes()
	var challenge secp256k1.ModNScalar
	challengeHash := taggedHash("BIP0340/challenge", r[:], h.publicKey[:], message)
	challenge.SetBytes(&challengeHash)
	s := challenge.Mul(&secret).Add(&nonce).Bytes()
	return append(r[:], s[:]...), nil
}

// taggedHash is BIP-340's hash_tag(parts): SHA-256 of SHA-256(tag) twice, then the parts.
func taggedHash(tag string, parts ...[]byte) [32]byte {
	tagHash := sha256.Sum256([]byte(tag))
	hash := sha256.New()
	hash.Write(tagHash[:])
	hash.Write(tagHash[:])
	for _, part := range parts {
		hash.Write(part)
	}
	var sum [32]byte
	hash.Sum(sum[:0])
	return sum
}
