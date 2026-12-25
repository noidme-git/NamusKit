package seal

import (
	"bytes"
	"context"
	"crypto/hkdf"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"io"
	"sync"

	"github.com/decred/dcrd/dcrec/secp256k1/v4"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// The problems a LocalHolder finds.
const (
	// NotASecretKey is a key that isn't one BIP-340 takes: text other than 64 hex digits or an nsec, or a number
	// that is 0 or isn't below the curve's order.
	NotASecretKey strict.Problem = "not a secret key"
	// NoRandomness is no reader at all, or a reader that can't give the 32 random bytes a signature or a payload
	// takes. The error wraps the reader's too, when there is one.
	NoRandomness strict.Problem = "no randomness"
	// NotAPublicKey is a peer's key that isn't 64 lowercase hex digits of the x coordinate of a point of the curve.
	NotAPublicKey strict.Problem = "not a public key"
	// NoSignature is a signing BIP-340 gives up on: a nonce of 0, or a signature that doesn't verify. Neither happens
	// but by a fault, or by a chance below 2^-127.
	NoSignature strict.Problem = "no signature"
)

// KeyHolder holds one secret key and uses it without giving it out: it signs events, as every nostr.Signer does, and
// agrees NIP-44 conversation keys with other keys. A part that signs or opens takes one, so none of them holds a
// secret key itself: a command gives it a LocalHolder, and a test sealtest's Holder. Sign and ConversationKey take a
// context and may fail, so a part handles a holder that can't sign or agree a key, as sealtest's fails when a test
// tells it to.
//
// Only this package makes a ConversationKey, from a key it agreed, so every holder is one of this package's or wraps
// one, as sealtest's wraps a LocalHolder. A holder whose key stays on another machine and gives no conversation key
// out, as a remote signer does, doesn't fit this seam as it is.
type KeyHolder interface {
	nostr.Signer
	// ConversationKey is the NIP-44 version 2 conversation key the holder's key shares with peer, a public key as
	// 64 lowercase hex digits. It returns NotAPublicKey for a peer that isn't a key.
	ConversationKey(ctx context.Context, peer string) (ConversationKey, error)
}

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

// NewLocalHolder makes the holder of key, which is written as a key file holds it: 64 hex digits, in either case, or
// NIP-19's nsec, with any spaces or newlines before and after. It returns NotASecretKey for a key that isn't one,
// and never quotes the key in an error. random gives each signature's auxiliary randomness: crypto/rand's Reader in
// a command, a fixed reader in a test. With no reader it returns NoRandomness, so a command finds out as it starts,
// not at its first signature.
//
// Reading the key's text isn't constant time; it happens once, as the holder is made. Everything the holder does
// with the key afterwards is.
func NewLocalHolder(key []byte, random io.Reader) (*LocalHolder, error) {
	if random == nil {
		return nil, NoRandomness
	}
	var raw [32]byte
	defer clear(raw[:])
	text := bytes.TrimSpace(key)
	if len(text) == 2*len(raw) {
		if _, err := hex.Decode(raw[:], text); err != nil {
			return nil, NotASecretKey
		}
	} else {
		data, err := bech32Decode(string(text), "nsec")
		defer clear(data)
		if err != nil || len(data) != len(raw) {
			return nil, NotASecretKey
		}
		copy(raw[:], data)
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

// Sign returns event signed with the holder's key, as nostr.Signer says, with nil tags as an empty list, as
// ParseEvent reads them; the event it's given doesn't change. It checks the signature with nostr's Verify before it
// gives it out, as BIP-340 advises, and returns NoSignature if it doesn't verify, NoRandomness when the holder's
// reader can't give the auxiliary randomness, and ctx's error when ctx has ended.
func (h *LocalHolder) Sign(ctx context.Context, event nostr.Event) (nostr.Event, error) {
	if err := ctx.Err(); err != nil {
		return nostr.Event{}, err
	}
	event.PubKey = h.PublicKey()
	if event.Tags == nil {
		event.Tags = [][]string{}
	}
	event.ID = event.ComputeID()
	id, _ := hex.DecodeString(event.ID)
	signature, err := h.signMessage(id)
	if err != nil {
		return nostr.Event{}, err
	}
	event.Sig = hex.EncodeToString(signature)
	if event.Verify() != nil {
		return nostr.Event{}, NoSignature
	}
	return event, nil
}

// ConversationKey is the NIP-44 version 2 conversation key the holder shares with the owner of peer, a public key
// as 64 lowercase hex digits: HKDF-SHA256's extract, salted with "nip44-v2", of the x coordinate of the holder's key
// times peer's point, worked out in constant time. It returns NotAPublicKey for a peer that isn't a key, and ctx's
// error when ctx has ended.
func (h *LocalHolder) ConversationKey(ctx context.Context, peer string) (ConversationKey, error) {
	if err := ctx.Err(); err != nil {
		return ConversationKey{}, err
	}
	x, y, err := liftX(peer)
	if err != nil {
		return ConversationKey{}, err
	}
	secret := h.secret()
	defer secret.Zero()
	sharedX, _ := scalarMult(&secret, &x, &y).affine()
	shared := sharedX.Bytes()
	defer clear(shared[:])
	key, _ := hkdf.Extract(sha256.New, shared[:], []byte("nip44-v2"))
	defer clear(key)
	return newConversationKey([32]byte(key)), nil
}

// liftX is the point of the curve whose x coordinate a public key gives, with an even y (BIP-340's lift_x). It
// returns NotAPublicKey for text that isn't 64 lowercase hex digits, or an x with no point: past the field, or on the
// curve's twist.
func liftX(publicKey string) (x, y secp256k1.FieldVal, err error) {
	var raw [32]byte
	if !isLowercaseHex(publicKey, 2*len(raw)) {
		return x, y, NotAPublicKey
	}
	hex.Decode(raw[:], []byte(publicKey))
	if x.SetByteSlice(raw[:]) || !secp256k1.DecompressY(&x, false, &y) {
		return x, y, NotAPublicKey
	}
	return x, y, nil
}

// isLowercaseHex reports whether text is length lowercase hex digits.
func isLowercaseHex(text string, length int) bool {
	if len(text) != length {
		return false
	}
	for index := range len(text) {
		if c := text[index]; (c < '0' || c > '9') && (c < 'a' || c > 'f') {
			return false
		}
	}
	return true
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
