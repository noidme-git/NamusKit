package seal

import (
	"crypto/subtle"
	"encoding/hex"

	"github.com/decred/dcrd/dcrec/secp256k1/v4"
)

// The curve's arithmetic in constant time. The curve module's FieldVal and ModNScalar work in constant time, but its
// point multiplications (ScalarBaseMultNonConst, ScalarMultNonConst) branch and look tables up by the scalar, so the
// time they take tells the scalar. Here points are added with Renes, Costello and Batina's complete formula for
// curves y² = x³ + b ("Complete addition formulas for prime order elliptic curves", 2016, algorithm 7), which has no
// case for doubling or for the point at infinity, and multiplied by doubling and adding at every bit, keeping the sum
// or not by a constant-time copy. Nothing branches, and no memory is read at an address, on a secret.

// secp256k1's generator G (SEC 2, section 2.4.1).
const (
	generatorX = "79be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798"
	generatorY = "483ada7726a3c4655da4fbfc0e1108a8fd17b448a68554199c47d08ffb10d4b8"
)

// tripleB is 3·b for secp256k1's b = 7, which the addition formula multiplies by.
const tripleB = 21

// projectivePoint is a point of the curve in homogeneous projective coordinates: (X : Y : Z) is the point
// (X/Z, Y/Z), and (0 : 1 : 0) is the point at infinity. Its coordinates are always normalized.
type projectivePoint struct {
	x, y, z secp256k1.FieldVal
}

// generator is G, made afresh at each call, so the package holds no state.
func generator() *projectivePoint {
	var g projectivePoint
	x, _ := hex.DecodeString(generatorX)
	y, _ := hex.DecodeString(generatorY)
	g.x.SetByteSlice(x)
	g.y.SetByteSlice(y)
	g.z.SetInt(1)
	return &g
}

// set makes p a copy of other.
func (p *projectivePoint) set(other *projectivePoint) {
	p.x.Set(&other.x)
	p.y.Set(&other.y)
	p.z.Set(&other.z)
}

// setInfinity makes p the point at infinity.
func (p *projectivePoint) setInfinity() {
	p.x.Zero()
	p.y.SetInt(1)
	p.z.Zero()
}

// crossSum sets result to a1·b2 + a2·b1, worked out as (a1 + a2)(b1 + b2) − (a1·b1 + a2·b2), from the products
// a1·b1 and a2·b2 the caller already has. Every input is normalized, and so is result.
func crossSum(result, a1, a2, b1, b2, product1, product2 *secp256k1.FieldVal) {
	var sumA, sumB, products secp256k1.FieldVal
	sumA.Add2(a1, a2)
	sumB.Add2(b1, b2)
	products.Add2(product1, product2).Negate(2)
	result.Mul2(&sumA, &sumB).Add(&products).Normalize()
}

// add sets p to a + b, for any two points, a and b the same point or each other's negation or the point at infinity
// among them, in the same time whatever they are. p may be a or b.
func (p *projectivePoint) add(a, b *projectivePoint) {
	var xx, yy, zz, xy, yz, xz secp256k1.FieldVal
	xx.Mul2(&a.x, &b.x).Normalize()
	yy.Mul2(&a.y, &b.y).Normalize()
	zz.Mul2(&a.z, &b.z).Normalize()
	crossSum(&xy, &a.x, &a.y, &b.x, &b.y, &xx, &yy)
	crossSum(&yz, &a.y, &a.z, &b.y, &b.z, &yy, &zz)
	crossSum(&xz, &a.x, &a.z, &b.x, &b.z, &xx, &zz)

	var bzz3, yyMinus, yyPlus, byz3, xx3, bxx9 secp256k1.FieldVal
	bzz3.Set(&zz).MulInt(tripleB).Normalize()
	yyMinus.NegateVal(&bzz3, 1).Add(&yy).Normalize()
	yyPlus.Add2(&yy, &bzz3).Normalize()
	byz3.Set(&yz).MulInt(tripleB).Normalize()
	xx3.Set(&xx).MulInt(3).Normalize()
	bxx9.Set(&xx3).MulInt(tripleB).Normalize()

	// X = xy·(yy − 3b·zz) − 3b·yz·xz; Y = (yy + 3b·zz)(yy − 3b·zz) + 9b·xx·xz; Z = yz·(yy + 3b·zz) + 3·xx·xy.
	var term secp256k1.FieldVal
	term.Mul2(&byz3, &xz).Negate(1)
	p.x.Mul2(&xy, &yyMinus).Add(&term).Normalize()
	term.Mul2(&bxx9, &xz)
	p.y.Mul2(&yyPlus, &yyMinus).Add(&term).Normalize()
	term.Mul2(&xx3, &xy)
	p.z.Mul2(&yz, &yyPlus).Add(&term).Normalize()
}

// copyIf sets dst to src when bit is 1 and leaves it when bit is 0, in the same time either way. Both are
// normalized.
func copyIf(bit int, dst, src *secp256k1.FieldVal) {
	var to, from [32]byte
	dst.PutBytes(&to)
	src.PutBytes(&from)
	subtle.ConstantTimeCopy(bit, to[:], from[:])
	dst.SetBytes(&to)
}

// replaceIf sets p to other when bit is 1 and leaves it when bit is 0, in the same time either way.
func (p *projectivePoint) replaceIf(bit int, other *projectivePoint) {
	copyIf(bit, &p.x, &other.x)
	copyIf(bit, &p.y, &other.y)
	copyIf(bit, &p.z, &other.z)
}

// multiply is k·point, doubling and adding at each of k's 256 bits from the highest, so it takes the same time for
// every k.
func multiply(k *secp256k1.ModNScalar, point *projectivePoint) *projectivePoint {
	bits := k.Bytes()
	var product, sum projectivePoint
	product.setInfinity()
	for index := range 256 {
		bit := int(bits[index/8]>>(7-index%8)) & 1
		product.add(&product, &product)
		sum.add(&product, point)
		product.replaceIf(bit, &sum)
	}
	return &product
}

// scalarBaseMult is k·G.
func scalarBaseMult(k *secp256k1.ModNScalar) *projectivePoint {
	return multiply(k, generator())
}

// scalarMult is k·(x, y), for a point of the curve given by its normalized affine coordinates.
func scalarMult(k *secp256k1.ModNScalar, x, y *secp256k1.FieldVal) *projectivePoint {
	var point projectivePoint
	point.x.Set(x)
	point.y.Set(y)
	point.z.SetInt(1)
	return multiply(k, &point)
}

// affine is the point's affine coordinates, normalized. The point at infinity has none, and comes out as (0, 0).
func (p *projectivePoint) affine() (x, y secp256k1.FieldVal) {
	var inverse secp256k1.FieldVal
	inverse.Set(&p.z).Inverse()
	x.Mul2(&p.x, &inverse).Normalize()
	y.Mul2(&p.y, &inverse).Normalize()
	return x, y
}

// negateIf sets s to n − s when bit is 1 and leaves it when bit is 0, in the same time either way.
func negateIf(bit int, s *secp256k1.ModNScalar) {
	var negated secp256k1.ModNScalar
	negated.NegateVal(s)
	to, from := s.Bytes(), negated.Bytes()
	subtle.ConstantTimeCopy(bit, to[:], from[:])
	s.SetBytes(&to)
}
