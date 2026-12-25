package geohash_test

import (
	"errors"
	"math"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/geohash"
)

// The points the coverings are measured at: about 13 and about 29 degrees north.
var (
	near13North = geohash.Point{Latitude: 12.9716, Longitude: 77.5946}
	near29North = geohash.Point{Latitude: 28.6139, Longitude: 77.2090}
)

// The values per filter a read budget allows at most (atoms-CHECK AR4).
const filterBudget = 64

// Cover gives as many cells as come within the radius. The counts are an independent brute force's, which samples
// every nearby cell's edges on the sphere; none of the cells it counts lies within 2 m of the radius, so the cover's
// metre of slack for rounding changes none of them.
func TestCoverSizes(t *testing.T) {
	tests := []struct {
		name   string
		centre geohash.Point
		radius float64
		length int
		want   int
	}{
		{"1 km at length 6, 13 degrees north", near13North, 1_000, 6, 11},
		{"2.5 km at length 6, 13 degrees north", near13North, 2_500, 6, 39},
		{"5 km at length 5, 13 degrees north", near13North, 5_000, 5, 8},
		{"15 km at length 5, 13 degrees north", near13North, 15_000, 5, 42},
		{"30 km at length 4, 13 degrees north", near13North, 30_000, 4, 10},
		{"70 km at length 4, 13 degrees north", near13North, 70_000, 4, 34},
		{"1 km at length 6, 29 degrees north", near29North, 1_000, 6, 12},
		{"2.5 km at length 6, 29 degrees north", near29North, 2_500, 6, 44},
		{"5 km at length 5, 29 degrees north", near29North, 5_000, 5, 10},
		{"15 km at length 5, 29 degrees north", near29North, 15_000, 5, 48},
		{"30 km at length 4, 29 degrees north", near29North, 30_000, 4, 11},
		{"70 km at length 4, 29 degrees north", near29North, 70_000, 4, 35},
		{"no radius: the centre's cell", near13North, 0, 6, 1},
		{"across the 180th meridian", geohash.Point{Latitude: 0.5, Longitude: 179.999}, 1_000, 6, 8},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			cells, err := geohash.Cover(test.centre, test.radius, test.length, filterBudget)
			if err != nil {
				t.Fatalf("Cover: %v", err)
			}
			if len(cells) != test.want {
				t.Errorf("Cover gave %d cells, want %d: %v", len(cells), test.want, cells)
			}
			checkCover(t, test.centre, test.radius, test.length, cells)
		})
	}
}

// checkCover checks what every covering holds: the centre's cell first, cells of the one length, none twice, and the
// cell of every point a little inside the circle.
func checkCover(t *testing.T, centre geohash.Point, radius float64, length int, cells []string) {
	t.Helper()
	own, err := geohash.Encode(centre, length)
	if err != nil {
		t.Fatal(err)
	}
	if len(cells) == 0 || cells[0] != own {
		t.Fatalf("the covering doesn't start with the centre's cell %q: %v", own, cells)
	}
	for index, cell := range cells {
		if len(cell) != length || !geohash.Valid(cell) {
			t.Errorf("%q isn't a cell of length %d", cell, length)
		}
		if slices.Contains(cells[:index], cell) {
			t.Errorf("%q is in the covering twice", cell)
		}
	}
	for bearing := 0; bearing < 360; bearing += 5 {
		for _, share := range []float64{0.5, 0.999} {
			cell, err := geohash.Encode(destination(centre, radius*share, float64(bearing)), length)
			if err != nil {
				t.Fatal(err)
			}
			if !slices.Contains(cells, cell) {
				t.Errorf("the point %.0f m away on bearing %d is in %q, which the covering leaves out",
					radius*share, bearing, cell)
			}
		}
	}
}

// destination is the point distance metres from start on a bearing in degrees clockwise from the north, on the
// sphere Distance measures on.
func destination(start geohash.Point, distance, bearing float64) geohash.Point {
	radians := math.Pi / 180
	angle := distance / 6_371_008.8
	latitude, longitude, heading := start.Latitude*radians, start.Longitude*radians, bearing*radians
	end := math.Asin(math.Sin(latitude)*math.Cos(angle) + math.Cos(latitude)*math.Sin(angle)*math.Cos(heading))
	east := longitude + math.Atan2(math.Sin(heading)*math.Sin(angle)*math.Cos(latitude),
		math.Cos(angle)-math.Sin(latitude)*math.Sin(end))
	east = math.Remainder(east, 2*math.Pi)
	return geohash.Point{Latitude: end / radians, Longitude: east / radians}
}

// A covering across the 180th meridian takes cells from both its sides.
func TestCoverCrossesTheMeridian(t *testing.T) {
	cells, err := geohash.Cover(geohash.Point{Latitude: 0.5, Longitude: 179.999}, 1_000, 6, filterBudget)
	if err != nil {
		t.Fatal(err)
	}
	var east, west bool
	for _, cell := range cells {
		box, err := geohash.Decode(cell)
		if err != nil {
			t.Fatal(err)
		}
		east = east || box.West > 0
		west = west || box.East < 0
	}
	if !east || !west {
		t.Errorf("the covering %v keeps to one side of the meridian", cells)
	}
}

// Cover refuses a covering of more cells than the budget, so a reader asks at a shorter length instead; a budget the
// covering just fits is enough.
func TestCoverRefusesOverTheBudget(t *testing.T) {
	tests := []struct {
		name   string
		centre geohash.Point
		radius float64
		length int
		budget int
		want   error
	}{
		{"10 km at length 6 needs 482", near13North, 10_000, 6, filterBudget, geohash.ErrBudget},
		{"10 km at length 6 needs 535 at 29 degrees north", near29North, 10_000, 6, filterBudget, geohash.ErrBudget},
		{"one cell over", near13North, 2_500, 6, 38, geohash.ErrBudget},
		{"just enough", near13North, 2_500, 6, 39, nil},
		{"no budget", near13North, 0, 6, 0, geohash.ErrBudget},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			cells, err := geohash.Cover(test.centre, test.radius, test.length, test.budget)
			if !errors.Is(err, test.want) {
				t.Fatalf("Cover gave %d cells and %v, want %v", len(cells), err, test.want)
			}
			if test.want != nil && cells != nil {
				t.Errorf("a refusal gave cells: %v", cells)
			}
		})
	}
}

// Cover refuses a centre off the globe, a length outside 1 to 12 and a radius that isn't a distance.
func TestCoverRefusesItsArguments(t *testing.T) {
	tests := []struct {
		name   string
		centre geohash.Point
		radius float64
		length int
		want   error
	}{
		{"north of the pole", geohash.Point{Latitude: 90.5, Longitude: 0}, 1_000, 6, geohash.ErrPoint},
		{"no length", near13North, 1_000, 0, geohash.ErrLength},
		{"past the longest", near13North, 1_000, 13, geohash.ErrLength},
		{"a negative radius", near13North, -1, 6, geohash.ErrRadius},
		{"not a number", near13North, math.NaN(), 6, geohash.ErrRadius},
		{"an infinite radius", near13North, math.Inf(1), 6, geohash.ErrRadius},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if cells, err := geohash.Cover(test.centre, test.radius, test.length, filterBudget); !errors.Is(err,
				test.want) || cells != nil {
				t.Fatalf("Cover gave %v, %v; want %v", cells, err, test.want)
			}
		})
	}
}
