package seal

import (
	"encoding/hex"
	"io"
	"testing"

	"github.com/decred/dcrd/dcrec/secp256k1/v4"

	"github.com/noidme-git/NamusKit/relay/testkit"
)

// The constant-time multiplications against the curve module's own, which are variable time in the scalar but
// widely used and checked: the same points for scalars at the edges of the group (1, 2, n − 2, n − 1, and powers of
// two) and for scalars and points drawn from a fixed seed.

// edgeScalars are scalars where a doubling, an addition of a point to itself or to its negation, or the point at
// infinity comes up along the way.
func edgeScalars(t *testing.T) []secp256k1.ModNScalar {
	t.Helper()
	texts := []string{
		"0000000000000000000000000000000000000000000000000000000000000001",
		"0000000000000000000000000000000000000000000000000000000000000002",
		"0000000000000000000000000000000000000000000000000000000000000003",
		"8000000000000000000000000000000000000000000000000000000000000000",
		"7fffffffffffffffffffffffffffffff5d576e7357a4501ddfe92f46681b20a0",
		"7fffffffffffffffffffffffffffffff5d576e7357a4501ddfe92f46681b20a1",
		"fffffffffffffffffffffffffffffffebaaedce6af48a03bbfd25e8cd036413f",
		"fffffffffffffffffffffffffffffffebaaedce6af48a03bbfd25e8cd0364140",
		"fffffffffffffffffffffffffffffffe00000000000000000000000000000000",
		"00000000000000000000000000000000ffffffffffffffffffffffffffffffff",
	}
	var scalars []secp256k1.ModNScalar
	for _, text := range texts {
		data, err := hex.DecodeString(text)
		if err != nil {
			t.Fatal(err)
		}
		var scalar secp256k1.ModNScalar
		if scalar.SetByteSlice(data) {
			t.Fatalf("%s isn't below the order", text)
		}
		scalars = append(scalars, scalar)
	}
	return scalars
}

// drawnScalars are count nonzero scalars read from random.
func drawnScalars(t *testing.T, random io.Reader, count int) []secp256k1.ModNScalar {
	t.Helper()
	var scalars []secp256k1.ModNScalar
	for len(scalars) < count {
		var data [32]byte
		if _, err := io.ReadFull(random, data[:]); err != nil {
			t.Fatal(err)
		}
		var scalar secp256k1.ModNScalar
		if overflow := scalar.SetBytes(&data); overflow != 0 || scalar.IsZero() {
			continue
		}
		scalars = append(scalars, scalar)
	}
	return scalars
}

// affineOf is the curve module's point as its affine coordinates, in hex.
func affineOf(point secp256k1.JacobianPoint) (x, y string) {
	point.ToAffine()
	return point.X.String(), point.Y.String()
}

func TestScalarBaseMultIsTheCurveModulesProduct(t *testing.T) {
	scalars := append(edgeScalars(t), drawnScalars(t, testkit.Random("base"), 40)...)
	for index, scalar := range scalars {
		var want secp256k1.JacobianPoint
		secp256k1.ScalarBaseMultNonConst(&scalar, &want)
		wantX, wantY := affineOf(want)
		x, y := scalarBaseMult(&scalar).affine()
		if x.String() != wantX || y.String() != wantY {
			t.Errorf("scalar %d (%s): got (%s, %s), want (%s, %s)", index, scalar.String(), x.String(), y.String(),
				wantX, wantY)
		}
	}
}

func TestScalarMultIsTheCurveModulesProduct(t *testing.T) {
	random := testkit.Random("points")
	points := drawnScalars(t, random, 8)
	scalars := append(edgeScalars(t), drawnScalars(t, random, 16)...)
	for pointIndex, pointScalar := range points {
		var base secp256k1.JacobianPoint
		secp256k1.ScalarBaseMultNonConst(&pointScalar, &base)
		base.ToAffine()
		for index, scalar := range scalars {
			var want secp256k1.JacobianPoint
			secp256k1.ScalarMultNonConst(&scalar, &base, &want)
			wantX, wantY := affineOf(want)
			x, y := scalarMult(&scalar, &base.X, &base.Y).affine()
			if x.String() != wantX || y.String() != wantY {
				t.Errorf("point %d, scalar %d: got (%s, %s), want (%s, %s)", pointIndex, index, x.String(),
					y.String(), wantX, wantY)
			}
		}
	}
}

// The complete formula adds any two points: a point to itself, to its negation (the point at infinity, which has
// no affine form and comes out as (0, 0)), and to the point at infinity.
func TestAddIsComplete(t *testing.T) {
	one := edgeScalars(t)[0]
	generator := scalarBaseMult(&one)
	var negated projectivePoint
	negated.set(generator)
	negated.y.Negate(1).Normalize()
	var infinity projectivePoint
	infinity.setInfinity()
	two := edgeScalars(t)[1]
	wantDoubleX, wantDoubleY := scalarBaseMult(&two).affine()
	tests := []struct {
		name         string
		a, b         *projectivePoint
		wantX, wantY string
	}{
		{"G + G", generator, generator, wantDoubleX.String(), wantDoubleY.String()},
		{"G + -G", generator, &negated, zeroHex, zeroHex},
		{"G + infinity", generator, &infinity, generatorX, generatorY},
		{"infinity + G", &infinity, generator, generatorX, generatorY},
		{"infinity + infinity", &infinity, &infinity, zeroHex, zeroHex},
	}
	for _, test := range tests {
		var sum projectivePoint
		sum.add(test.a, test.b)
		x, y := sum.affine()
		if x.String() != test.wantX || y.String() != test.wantY {
			t.Errorf("%s: got (%s, %s), want (%s, %s)", test.name, x.String(), y.String(), test.wantX, test.wantY)
		}
	}
}

// zeroHex is 0 as FieldVal's String writes it.
const zeroHex = "0000000000000000000000000000000000000000000000000000000000000000"
