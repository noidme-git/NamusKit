package query_test

import (
	"errors"
	"math"
	"testing"

	"github.com/noidme-git/NamusKit/relay/geohash"
	"github.com/noidme-git/NamusKit/relay/search/query"
)

// The points the radius table is measured at: about 13 and about 29 degrees north, where relay/geohash's covering
// sizes were counted by an independent brute force.
var (
	near13North = geohash.Point{Latitude: 12.9716, Longitude: 77.5946}
	near29North = geohash.Point{Latitude: 28.6139, Longitude: 77.2090}
)

// An area takes the finest length whose covering stays within the cell limit. The counts are relay/geohash's brute
// force's; at the next finer length each circle needs more than the limit's cells (a 5 km circle is about 108 cells
// of 0.73 km² at length 6), so the length is the finest that fits.
func TestAreaRadiusTable(t *testing.T) {
	tests := []struct {
		name       string
		centre     geohash.Point
		kilometres float64
		limits     query.AreaLimits
		length     int
		cells      int // zero: any number up to the limit
	}{
		{"no radius: the centre's cell", near13North, 0, query.AreaLimits{}, 6, 1},
		{"1 km, 13 degrees north", near13North, 1, query.AreaLimits{}, 6, 11},
		{"2.5 km, 13 degrees north", near13North, 2.5, query.AreaLimits{}, 6, 39},
		{"5 km, 13 degrees north", near13North, 5, query.AreaLimits{}, 5, 8},
		{"15 km, 13 degrees north", near13North, 15, query.AreaLimits{}, 5, 42},
		{"30 km, 13 degrees north", near13North, 30, query.AreaLimits{}, 4, 10},
		{"70 km, 13 degrees north", near13North, 70, query.AreaLimits{}, 4, 34},
		{"300 km, 13 degrees north", near13North, 300, query.AreaLimits{}, 3, 0},
		{"1 km, 29 degrees north", near29North, 1, query.AreaLimits{}, 6, 12},
		{"2.5 km, 29 degrees north", near29North, 2.5, query.AreaLimits{}, 6, 44},
		{"5 km, 29 degrees north", near29North, 5, query.AreaLimits{}, 5, 10},
		{"15 km, 29 degrees north", near29North, 15, query.AreaLimits{}, 5, 48},
		{"30 km, 29 degrees north", near29North, 30, query.AreaLimits{}, 4, 11},
		{"70 km, 29 degrees north", near29North, 70, query.AreaLimits{}, 4, 35},
		{"a limit of 40 cells, which 39 fit", near13North, 2.5, query.AreaLimits{Cells: 40}, 6, 39},
		{"a limit of 40 cells, which 44 don't", near29North, 2.5, query.AreaLimits{Cells: 40}, 5, 0},
		{"lengths up to 5", near13North, 1, query.AreaLimits{Longest: 5}, 5, 0},
		{"lengths up to 7", near13North, 0, query.AreaLimits{Longest: 7}, 7, 1},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			area, err := query.NewArea(test.centre, test.kilometres*1000, test.limits)
			if err != nil {
				t.Fatalf("NewArea: %v", err)
			}
			limit := test.limits.Cells
			if limit == 0 {
				limit = 64
			}
			if len(area.Cells) == 0 || len(area.Cells[0]) != test.length {
				t.Fatalf("NewArea gave cells %v, want cells of length %d", area.Cells, test.length)
			}
			if test.cells != 0 && len(area.Cells) != test.cells || len(area.Cells) > limit {
				t.Errorf("NewArea gave %d cells, want %d, and at most %d", len(area.Cells), test.cells, limit)
			}
			if area.Centre != test.centre || area.Radius != test.kilometres*1000 {
				t.Errorf("NewArea gave the circle %+v and %v m, want %+v and %v m",
					area.Centre, area.Radius, test.centre, test.kilometres*1000)
			}
		})
	}
}

// A circle wider than the limit's cells cover at the shortest length is refused, and so are a centre off the globe,
// a radius that isn't a distance, and limits no covering can keep.
func TestAreaRefuses(t *testing.T) {
	tests := []struct {
		name   string
		centre geohash.Point
		radius float64
		limits query.AreaLimits
		want   error
	}{
		{"2,000 km", near13North, 2_000_000, query.AreaLimits{}, query.ErrTooWide},
		{"300 km with nothing shorter than length 4", near13North, 300_000, query.AreaLimits{Shortest: 4},
			query.ErrTooWide},
		{"a centre off the globe", geohash.Point{Latitude: 91}, 1_000, query.AreaLimits{}, geohash.ErrPoint},
		{"a radius below zero", near13North, -1, query.AreaLimits{}, geohash.ErrRadius},
		{"a radius that is not a number", near13North, math.NaN(), query.AreaLimits{}, geohash.ErrRadius},
		{"an infinite radius", near13North, math.Inf(1), query.AreaLimits{}, geohash.ErrRadius},
		{"cells below zero", near13North, 1_000, query.AreaLimits{Cells: -1}, query.ErrLimits},
		{"the shortest over the longest", near13North, 1_000, query.AreaLimits{Shortest: 5, Longest: 4},
			query.ErrLimits},
		{"a length below 1", near13North, 1_000, query.AreaLimits{Shortest: -3}, query.ErrLimits},
		{"a length over 12", near13North, 1_000, query.AreaLimits{Longest: 13}, query.ErrLimits},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if area, err := query.NewArea(test.centre, test.radius, test.limits); !errors.Is(err, test.want) {
				t.Errorf("NewArea = %d cells, %v; want %v", len(area.Cells), err, test.want)
			}
		})
	}
}
