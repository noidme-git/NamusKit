package geohash_test

import (
	"errors"
	"math"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/geohash"
)

// Encode gives the published examples: Wikipedia's ezs42 and u4pruydqqvj, and ngeohash's ww8p1r4t8. The corners of
// the world are the first and the last cells.
func TestEncode(t *testing.T) {
	tests := []struct {
		name   string
		point  geohash.Point
		length int
		want   string
	}{
		{"Wikipedia's example", geohash.Point{Latitude: 42.6, Longitude: -5.6}, 5, "ezs42"},
		{"geohash.org's example", geohash.Point{Latitude: 57.64911, Longitude: 10.40744}, 11, "u4pruydqqvj"},
		{"ngeohash's example", geohash.Point{Latitude: 37.8324, Longitude: 112.5584}, 9, "ww8p1r4t8"},
		{"the north-east corner", geohash.Point{Latitude: 90, Longitude: 180}, 4, "zzzz"},
		{"the south-west corner", geohash.Point{Latitude: -90, Longitude: -180}, 4, "0000"},
		{"the longest cell", geohash.Point{Latitude: 37.8324, Longitude: 112.5584}, 12, "ww8p1r4t8yd0"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, err := geohash.Encode(test.point, test.length)
			if err != nil || got != test.want {
				t.Fatalf("Encode(%v, %d) = %q, %v; want %q", test.point, test.length, got, err, test.want)
			}
		})
	}
}

// Encode refuses a length outside 1 to 12 and a point off the globe.
func TestEncodeRefuses(t *testing.T) {
	tests := []struct {
		name   string
		point  geohash.Point
		length int
		want   error
	}{
		{"no length", geohash.Point{}, 0, geohash.ErrLength},
		{"a length over 12", geohash.Point{}, 13, geohash.ErrLength},
		{"north of the pole", geohash.Point{Latitude: 90.5}, 6, geohash.ErrPoint},
		{"south of the pole", geohash.Point{Latitude: -91}, 6, geohash.ErrPoint},
		{"east of 180", geohash.Point{Longitude: 180.5}, 6, geohash.ErrPoint},
		{"west of -180", geohash.Point{Longitude: -181}, 6, geohash.ErrPoint},
		{"a latitude that isn't a number", geohash.Point{Latitude: math.NaN()}, 6, geohash.ErrPoint},
		{"an infinite longitude", geohash.Point{Longitude: math.Inf(-1)}, 6, geohash.ErrPoint},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got, err := geohash.Encode(test.point, test.length); !errors.Is(err, test.want) {
				t.Fatalf("Encode(%v, %d) = %q, %v; want %v", test.point, test.length, got, err, test.want)
			}
		})
	}
}

// Decode gives a cell's box and its centre, exactly: ngeohash's published box for ww8p1r4t8, and Wikipedia's
// ezs42, whose centre it gives as 42.605, -5.603.
func TestDecode(t *testing.T) {
	tests := []struct {
		cell   string
		box    geohash.Box
		centre geohash.Point
	}{
		{"ww8p1r4t8",
			geohash.Box{South: 37.83236503601074, West: 112.55836486816406, North: 37.83240795135498,
				East: 112.5584077835083},
			geohash.Point{Latitude: 37.83238649368286, Longitude: 112.55838632583618}},
		{"ezs42",
			geohash.Box{South: 42.5830078125, West: -5.625, North: 42.626953125, East: -5.5810546875},
			geohash.Point{Latitude: 42.60498046875, Longitude: -5.60302734375}},
		{"0", geohash.Box{South: -90, West: -180, North: -45, East: -135},
			geohash.Point{Latitude: -67.5, Longitude: -157.5}},
	}
	for _, test := range tests {
		t.Run(test.cell, func(t *testing.T) {
			box, err := geohash.Decode(test.cell)
			if err != nil || box != test.box {
				t.Fatalf("Decode(%q) = %+v, %v; want %+v", test.cell, box, err, test.box)
			}
			if got := box.Centre(); got != test.centre {
				t.Fatalf("centre of %q = %+v, want %+v", test.cell, got, test.centre)
			}
		})
	}
}

// Valid takes 1 to 12 characters of the geohash alphabet, in lower case, and nothing else; Decode refuses the rest.
func TestValid(t *testing.T) {
	tests := []struct {
		cell  string
		valid bool
	}{
		{"tdr1v9", true},
		{"0", true},
		{"ww8p1r4t8yd0", true},
		{"", false},
		{"ww8p1r4t8yd0b", false},
		{"TDR1V9", false},
		{"tdr1a9", false},
		{"tdr1i9", false},
		{"tdr1l9", false},
		{"tdr1o9", false},
		{"tdr 1v", false},
		{"tdr1v9\x00", false},
		{"tdr1vé", false},
	}
	for _, test := range tests {
		t.Run(test.cell, func(t *testing.T) {
			if got := geohash.Valid(test.cell); got != test.valid {
				t.Fatalf("Valid(%q) = %v, want %v", test.cell, got, test.valid)
			}
			if _, err := geohash.Decode(test.cell); test.valid == errors.Is(err, geohash.ErrCell) {
				t.Fatalf("Decode(%q) = %v; valid %v", test.cell, err, test.valid)
			}
		})
	}
}

// Neighbours gives the cells around a cell clockwise from the north, across a cell's edge, across the antimeridian
// either way, and leaving out what lies beyond a pole. ngeohash publishes dqcjq's.
func TestNeighbours(t *testing.T) {
	tests := []struct {
		name string
		cell string
		want []string
	}{
		{"within a parent cell and across its edges", "dqcjq",
			[]string{"dqcjw", "dqcjx", "dqcjr", "dqcjp", "dqcjn", "dqcjj", "dqcjm", "dqcjt"}},
		{"east across the antimeridian", "xbpv",
			[]string{"xbpy", "800n", "800j", "800h", "xbpu", "xbps", "xbpt", "xbpw"}},
		{"west across the antimeridian", "21bp",
			[]string{"2400", "2402", "21br", "21bq", "21bn", "rczy", "rczz", "rfpb"}},
		{"nothing north of the north pole", "b", []string{"c", "9", "8", "x", "z"}},
		{"nothing south of the south pole", "0", []string{"2", "3", "1", "p", "r"}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, err := geohash.Neighbours(test.cell)
			if err != nil || !slices.Equal(got, test.want) {
				t.Fatalf("Neighbours(%q) = %q, %v; want %q", test.cell, got, err, test.want)
			}
		})
	}
	if _, err := geohash.Neighbours("tdr1a9"); !errors.Is(err, geohash.ErrCell) {
		t.Fatalf("Neighbours of a cell outside the alphabet = %v, want ErrCell", err)
	}
}

// Chain gives each prefix of a cell from the shortest length asked for to the cell's own, the tags a listing
// carries at every length from 3 to 6; it refuses a length the cell doesn't have.
func TestChain(t *testing.T) {
	tests := []struct {
		name     string
		cell     string
		shortest int
		want     []string
		err      error
	}{
		{"from 3 to 6", "tdr1v9", 3, []string{"tdr", "tdr1", "tdr1v", "tdr1v9"}, nil},
		{"the cell alone", "tdr1v9", 6, []string{"tdr1v9"}, nil},
		{"from 1", "tdr", 1, []string{"t", "td", "tdr"}, nil},
		{"a shortest length of zero", "tdr1v9", 0, nil, geohash.ErrLength},
		{"a shortest length over the cell's", "tdr1v9", 7, nil, geohash.ErrLength},
		{"not a cell", "tdr1V9", 3, nil, geohash.ErrCell},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, err := geohash.Chain(test.cell, test.shortest)
			if !errors.Is(err, test.err) || !slices.Equal(got, test.want) {
				t.Fatalf("Chain(%q, %d) = %q, %v; want %q, %v", test.cell, test.shortest, got, err, test.want, test.err)
			}
		})
	}
}

// Distance is the great-circle distance in metres on a sphere of the Earth's mean radius, 6371008.8 m: a degree is
// π × 6371008.8 / 180 m and a quarter of a great circle π × 6371008.8 / 2 m, along a meridian, along the equator and
// across the antimeridian alike.
func TestDistance(t *testing.T) {
	const degree, quarter = 111_195.080_233_5, 10_007_557.221_018
	place := geohash.Point{Latitude: 12.9716, Longitude: 77.5946}
	tests := []struct {
		name     string
		from, to geohash.Point
		want     float64
	}{
		{"a degree along a meridian", geohash.Point{Latitude: 12, Longitude: 77}, geohash.Point{Latitude: 13,
			Longitude: 77}, degree},
		{"a degree along the equator, across the antimeridian", geohash.Point{Longitude: 179.5},
			geohash.Point{Longitude: -179.5}, degree},
		{"the equator to the north pole", geohash.Point{Longitude: 30}, geohash.Point{Latitude: 90}, quarter},
		{"a quarter of the equator", geohash.Point{Longitude: -45}, geohash.Point{Longitude: 45}, quarter},
		{"a point to itself", place, place, 0},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := geohash.Distance(test.from, test.to); math.Abs(got-test.want) > 0.001 {
				t.Fatalf("Distance = %v m, want %v", got, test.want)
			}
			if there, back := geohash.Distance(test.from, test.to), geohash.Distance(test.to, test.from); there != back {
				t.Fatalf("Distance there = %v m, back = %v m", there, back)
			}
		})
	}
}
