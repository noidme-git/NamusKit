package nostr

import (
	"crypto/sha256"
	"encoding/hex"
	"math/big"
)

// Verify checks the event as a relay must before it keeps or serves it: that its ID is ComputeID, the hash of its
// fields, and that its signature is its public key's BIP-340 signature of that ID. It returns WrongID or BadSignature,
// in that order, or nil when both hold.
//
// It works on public data only (an event's key, ID and signature, which anyone may read), with math/big, which isn't
// constant time: never give it a secret, and never use its arithmetic to sign. It multiplies points of the curve,
// which costs far more than ParseEvent, so a caller refuses what it can before it verifies.
func (e Event) Verify() error {
	if e.ComputeID() != e.ID {
		return WrongID
	}
	if !isLowercaseHex(e.PubKey, 64) || !isLowercaseHex(e.Sig, 128) {
		return BadSignature
	}
	publicKey, _ := hex.DecodeString(e.PubKey)
	id, _ := hex.DecodeString(e.ID)
	signature, _ := hex.DecodeString(e.Sig)
	if !verifySchnorr(publicKey, id, signature) {
		return BadSignature
	}
	return nil
}

// secp256k1's numbers (SEC 2, section 2.4.1): the field's prime p, the group's order n, and the generator G.
const (
	fieldPrime = "fffffffffffffffffffffffffffffffffffffffffffffffffffffffefffffc2f"
	groupOrder = "fffffffffffffffffffffffffffffffebaaedce6af48a03bbfd25e8cd0364141"
	generatorX = "79be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798"
	generatorY = "483ada7726a3c4655da4fbfc0e1108a8fd17b448a68554199c47d08ffb10d4b8"
)

// curve is secp256k1's arithmetic on math/big, for public values only. Each check makes its own, so the package
// holds no state.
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

// verifySchnorr reports whether signature (64 bytes) is BIP-340's signature of message (of any length) by publicKey
// (32 bytes: an x coordinate). It follows BIP-340's Verify step by step.
func verifySchnorr(publicKey, message, signature []byte) bool {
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
