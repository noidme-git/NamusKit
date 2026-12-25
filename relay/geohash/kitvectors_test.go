package geohash_test

import (
	"encoding/json"
	"errors"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/geohash"
	"github.com/noidme-git/NamusKit/relay/vectors"
)

// operation is the key every case of the geohash area gives first: what the case checks.
type operation struct {
	Operation string `json:"operation"`
}

// A point and a length, for encode.
type encodeInput struct {
	operation
	Latitude  float64 `json:"latitude"`
	Longitude float64 `json:"longitude"`
	Length    int     `json:"length"`
}

// One cell, for bounds and neighbors.
type cellInput struct {
	operation
	Cell string `json:"cell"`
}

// A cell and the lengths of its chain, both included, for chain. A longest past the cell's own length takes the
// cell's.
type chainInput struct {
	operation
	Cell     string `json:"cell"`
	Shortest int    `json:"shortest"`
	Longest  int    `json:"longest"`
}

// A circle, the cells' length and the most cells, for covering.
type coveringInput struct {
	operation
	Latitude     float64 `json:"latitude"`
	Longitude    float64 `json:"longitude"`
	RadiusMeters float64 `json:"radiusMeters"`
	Length       int     `json:"length"`
	Limit        int     `json:"limit"`
}

// The cell a point is in.
type cellExpect struct {
	Cell string `json:"cell"`
}

// A cell's edges, in degrees.
type boundsExpect struct {
	South float64 `json:"south"`
	North float64 `json:"north"`
	West  float64 `json:"west"`
	East  float64 `json:"east"`
}

// Cells in their order; for a covering, nil when it needs more cells than its limit, which the area writes as null.
type cellsExpect struct {
	Cells *[]string `json:"cells"`
}

// Geohash gives every case of the kit's geohash vectors what the kit gives it: each encode's cell, each cell's box
// and neighbours, each chain and each covering, in the kit's order, and no covering past its limit. The kit has
// written the area, so a run without it fails; a case that disagrees fails at its first difference, naming itself.
func TestGeohashVectors(t *testing.T) {
	vectors.Require(t, "geohash").Run(t, func(t *testing.T, c vectors.Case) {
		var read operation
		if err := json.Unmarshal(c.Input, &read); err != nil {
			t.Fatalf("its input: %v", err)
		}
		switch read.Operation {
		case "encode":
			checkEncode(t, c)
		case "bounds":
			checkBounds(t, c)
		case "neighbors":
			checkNeighbours(t, c)
		case "chain":
			checkChain(t, c)
		case "covering":
			checkCovering(t, c)
		default:
			t.Fatalf("operation %q isn't one the geohash area defines", read.Operation)
		}
	})
}

// checkEncode checks that Encode gives the case's cell.
func checkEncode(t *testing.T, c vectors.Case) {
	t.Helper()
	var input encodeInput
	var expect cellExpect
	c.Decode(t, &input, &expect)
	point := geohash.Point{Latitude: input.Latitude, Longitude: input.Longitude}
	if got, err := geohash.Encode(point, input.Length); err != nil || got != expect.Cell {
		t.Fatalf("Encode(%v, %d) = %q, %v; want %q", point, input.Length, got, err, expect.Cell)
	}
}

// checkBounds checks that Decode gives the case's edges, exactly: a cell's edges are sums of powers of two, which
// floating point holds without rounding.
func checkBounds(t *testing.T, c vectors.Case) {
	t.Helper()
	var input cellInput
	var expect boundsExpect
	c.Decode(t, &input, &expect)
	want := geohash.Box{South: expect.South, West: expect.West, North: expect.North, East: expect.East}
	if got, err := geohash.Decode(input.Cell); err != nil || got != want {
		t.Fatalf("Decode(%q) = %+v, %v; want %+v", input.Cell, got, err, want)
	}
}

// checkNeighbours checks that Neighbours gives the case's cells, in its order.
func checkNeighbours(t *testing.T, c vectors.Case) {
	t.Helper()
	var input cellInput
	var expect cellsExpect
	c.Decode(t, &input, &expect)
	want := listed(t, expect)
	if got, err := geohash.Neighbours(input.Cell); err != nil || !slices.Equal(got, want) {
		t.Fatalf("Neighbours(%q) = %q, %v; want %q", input.Cell, got, err, want)
	}
}

// checkChain checks that Chain gives the case's cells: the prefixes of its cell, cut at its longest length, from its
// shortest up.
func checkChain(t *testing.T, c vectors.Case) {
	t.Helper()
	var input chainInput
	var expect cellsExpect
	c.Decode(t, &input, &expect)
	want := listed(t, expect)
	cell := input.Cell[:min(max(input.Longest, 0), len(input.Cell))]
	if got, err := geohash.Chain(cell, input.Shortest); err != nil || !slices.Equal(got, want) {
		t.Fatalf("Chain(%q, %d) = %q, %v; want %q", cell, input.Shortest, got, err, want)
	}
}

// checkCovering checks that Cover gives the case's cells in its order, or refuses over the budget where the case has
// none.
func checkCovering(t *testing.T, c vectors.Case) {
	t.Helper()
	var input coveringInput
	var expect cellsExpect
	c.Decode(t, &input, &expect)
	centre := geohash.Point{Latitude: input.Latitude, Longitude: input.Longitude}
	got, err := geohash.Cover(centre, input.RadiusMeters, input.Length, input.Limit)
	if expect.Cells == nil {
		if !errors.Is(err, geohash.ErrBudget) {
			t.Fatalf("Cover(%v, %v, %d, %d) = %q, %v; want %v", centre, input.RadiusMeters, input.Length,
				input.Limit, got, err, geohash.ErrBudget)
		}
		return
	}
	if err != nil || !slices.Equal(got, *expect.Cells) {
		t.Fatalf("Cover(%v, %v, %d, %d) = %q, %v; want %q", centre, input.RadiusMeters, input.Length, input.Limit,
			got, err, *expect.Cells)
	}
}

// listed gives the cells a case lists, failing it when it gives null, which only a covering past its limit may.
func listed(t *testing.T, expect cellsExpect) []string {
	t.Helper()
	if expect.Cells == nil {
		t.Fatal("its expect gives the cells as null, which only a covering may")
	}
	return *expect.Cells
}
