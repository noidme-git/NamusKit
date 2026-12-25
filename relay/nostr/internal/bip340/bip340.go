// Package bip340 is BIP-340's Schnorr signatures on secp256k1, worked on math/big: Verify, for the public data
// package nostr checks, and PublicKey and Sign, for the keys of test support, which are public too. math/big isn't
// constant time, so the time it takes can tell a secret it works on: never give Sign or PublicKey a key that
// protects anything. Being internal, only the packages under relay/nostr can import it, and package nostr only
// verifies.
//
// Level: atom.
package bip340

import (
	"crypto/sha256"
	"math/big"

	"github.com/noidme-git/NamusKit/relay/strict"
)

// The problems Sign and PublicKey find.
const (
	// NotASecretKey is a secret key that isn't 32 bytes, or is 0, or isn't below the curve's order.
	NotASecretKey strict.Problem = "not a secret key"
	// NotAuxiliary is auxiliary randomness that isn't 32 bytes.
	NotAuxiliary strict.Problem = "auxiliary randomness isn't 32 bytes"
	// NoSignature is a signing BIP-340 gives up on: a nonce of 0, or a signature that doesn't verify. Neither happens
	// but by a fault, or by a chance below 2^-127.
	NoSignature strict.Problem = "no signature"
)

// Verify reports whether signature (64 bytes) is BIP-340's signature of message (of any length) by publicKey (32
// bytes: an x coordinate). It follows BIP-340's Verify step by step.
func Verify(publicKey, message, signature []byte) bool {
	if len(publicKey) != 32 || len(signature) != 64 {
		return false
	}
	c := newCurve()
	key := c.liftX(new(big.Int).SetBytes(publicKey))
	if key == nil {
		return false
	}
	r := new(big.Int).SetBytes(signature[:32])
	s := new(big.Int).SetBytes(signature[32:])
	if r.Cmp(c.p) >= 0 || s.Cmp(c.n) >= 0 {
		return false
	}
	challenge := new(big.Int).SetBytes(taggedHash("BIP0340/challenge", signature[:32], publicKey, message))
	challenge.Mod(challenge, c.n)
	// R = s·G − e·P, taken as s·G + (n − e)·P.
	nonce := c.add(c.multiply(c.generator, s), c.multiply(key, new(big.Int).Sub(c.n, challenge)))
	return nonce != nil && nonce.y.Bit(0) == 0 && nonce.x.Cmp(r) == 0
}

// PublicKey is the public key of secretKey (32 bytes), as BIP-340 gives it: the x coordinate of its point, 32 bytes.
// It returns NotASecretKey for a secret key that isn't one. Test keys only: see the package's comment.
func PublicKey(secretKey []byte) ([]byte, error) {
	c := newCurve()
	scalar, err := c.secretScalar(secretKey)
	if err != nil {
		return nil, err
	}
	return bytes32(c.multiply(c.generator, scalar).x), nil
}

// Sign is BIP-340's signature of message (of any length) by secretKey (32 bytes), with auxiliary (32 bytes) as its
// auxiliary randomness, following BIP-340's Sign step by step: the same three inputs always give the same 64 bytes.
// It returns NotASecretKey, NotAuxiliary, or NoSignature when BIP-340 gives up. Test keys only: see the package's
// comment.
func Sign(secretKey, message, auxiliary []byte) ([]byte, error) {
	c := newCurve()
	scalar, err := c.secretScalar(secretKey)
	if err != nil {
		return nil, err
	}
	if len(auxiliary) != 32 {
		return nil, NotAuxiliary
	}
	key := c.multiply(c.generator, scalar)
	if key.y.Bit(0) == 1 {
		scalar.Sub(c.n, scalar)
	}
	publicKey := bytes32(key.x)
	masked := bytes32(scalar)
	for index, b := range taggedHash("BIP0340/aux", auxiliary) {
		masked[index] ^= b
	}
	nonce := new(big.Int).SetBytes(taggedHash("BIP0340/nonce", masked, publicKey, message))
	nonce.Mod(nonce, c.n)
	if nonce.Sign() == 0 {
		return nil, NoSignature
	}
	commitment := c.multiply(c.generator, nonce)
	if commitment.y.Bit(0) == 1 {
		nonce.Sub(c.n, nonce)
	}
	r := bytes32(commitment.x)
	challenge := new(big.Int).SetBytes(taggedHash("BIP0340/challenge", r, publicKey, message))
	challenge.Mod(challenge, c.n)
	s := challenge.Mul(challenge, scalar)
	s.Add(s, nonce).Mod(s, c.n)
	signature := append(r, bytes32(s)...)
	if !Verify(publicKey, message, signature) {
		return nil, NoSignature
	}
	return signature, nil
}

// secp256k1's numbers (SEC 2, section 2.4.1): the field's prime p, the group's order n, and the generator G.
const (
	fieldPrime = "fffffffffffffffffffffffffffffffffffffffffffffffffffffffefffffc2f"
	groupOrder = "fffffffffffffffffffffffffffffffebaaedce6af48a03bbfd25e8cd0364141"
	generatorX = "79be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798"
	generatorY = "483ada7726a3c4655da4fbfc0e1108a8fd17b448a68554199c47d08ffb10d4b8"
)

// curve is secp256k1's arithmetic on math/big. Each call makes its own, so the package holds no state.
type curve struct {
	p, n      *big.Int
	generator *point
}

// point is a point of the curve in affine coordinates; a nil *point is the point at infinity.
type point struct {
	x, y *big.Int
}

// newCurve makes secp256k1's numbers.
func newCurve() curve {
	number := func(digits string) *big.Int {
		value, _ := new(big.Int).SetString(digits, 16)
		return value
	}
	return curve{
		p:         number(fieldPrime),
		n:         number(groupOrder),
		generator: &point{x: number(generatorX), y: number(generatorY)},
	}
}

// secretScalar reads a secret key as BIP-340 does: 32 bytes, from 1 to n − 1.
func (c curve) secretScalar(secretKey []byte) (*big.Int, error) {
	if len(secretKey) != 32 {
		return nil, NotASecretKey
	}
	scalar := new(big.Int).SetBytes(secretKey)
	if scalar.Sign() == 0 || scalar.Cmp(c.n) >= 0 {
		return nil, NotASecretKey
	}
	return scalar, nil
}

// liftX is the point with x coordinate x and an even y, or nil when there's none (BIP-340's lift_x).
func (c curve) liftX(x *big.Int) *point {
	if x.Cmp(c.p) >= 0 {
		return nil
	}
	ySquared := new(big.Int).Exp(x, big.NewInt(3), c.p)
	ySquared.Add(ySquared, big.NewInt(7)).Mod(ySquared, c.p)
	// p ≡ 3 (mod 4), so c^((p+1)/4) is a square root of c, when c has one.
	exponent := new(big.Int).Add(c.p, big.NewInt(1))
	y := new(big.Int).Exp(ySquared, exponent.Rsh(exponent, 2), c.p)
	if new(big.Int).Exp(y, big.NewInt(2), c.p).Cmp(ySquared) != 0 {
		return nil
	}
	if y.Bit(0) == 1 {
		y.Sub(c.p, y)
	}
	return &point{x: new(big.Int).Set(x), y: y}
}

// add is a + b on the curve.
func (c curve) add(a, b *point) *point {
	if a == nil {
		return b
	}
	if b == nil {
		return a
	}
	var slope *big.Int
	if a.x.Cmp(b.x) == 0 {
		if a.y.Cmp(b.y) != 0 || a.y.Sign() == 0 {
			return nil // b is −a
		}
		// A tangent's slope: 3x² / 2y.
		numerator := new(big.Int).Mul(a.x, a.x)
		slope = c.divide(numerator.Mul(numerator, big.NewInt(3)), new(big.Int).Lsh(a.y, 1))
	} else {
		slope = c.divide(new(big.Int).Sub(b.y, a.y), new(big.Int).Sub(b.x, a.x))
	}
	x := new(big.Int).Mul(slope, slope)
	x.Sub(x, a.x).Sub(x, b.x).Mod(x, c.p)
	y := new(big.Int).Sub(a.x, x)
	y.Mul(y, slope).Sub(y, a.y).Mod(y, c.p)
	return &point{x: x, y: y}
}

// multiply is k·a on the curve, doubling and adding from k's highest bit.
func (c curve) multiply(a *point, k *big.Int) *point {
	var product *point
	for bit := k.BitLen() - 1; bit >= 0; bit-- {
		product = c.add(product, product)
		if k.Bit(bit) == 1 {
			product = c.add(product, a)
		}
	}
	return product
}

// divide is numerator / denominator in the field; it reuses numerator.
func (c curve) divide(numerator, denominator *big.Int) *big.Int {
	inverse := new(big.Int).ModInverse(new(big.Int).Mod(denominator, c.p), c.p)
	return numerator.Mul(numerator, inverse).Mod(numerator, c.p)
}

// bytes32 is a number below 2^256 as BIP-340's bytes(x): 32 bytes, big-endian.
func bytes32(number *big.Int) []byte {
	return number.FillBytes(make([]byte, 32))
}

// taggedHash is BIP-340's hash_tag(parts): SHA-256 of SHA-256(tag) twice, then the parts.
func taggedHash(tag string, parts ...[]byte) []byte {
	tagHash := sha256.Sum256([]byte(tag))
	hash := sha256.New()
	hash.Write(tagHash[:])
	hash.Write(tagHash[:])
	for _, part := range parts {
		hash.Write(part)
	}
	return hash.Sum(nil)
}
