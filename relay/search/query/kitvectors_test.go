package query_test

import (
	"encoding/json"
	"errors"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/geohash"
	"github.com/noidme-git/NamusKit/relay/search/query"
	"github.com/noidme-git/NamusKit/relay/vectors"
)

// coveringInput is a circle the kit covers: its centre, its radius in metres, the cells' length and the most cells.
type coveringInput struct {
	Operation    string  `json:"operation"`
	Latitude     float64 `json:"latitude"`
	Longitude    float64 `json:"longitude"`
	RadiusMeters float64 `json:"radiusMeters"`
	Length       int     `json:"length"`
	Limit        int     `json:"limit"`
}

// coveringExpect is the cells of the kit's covering, in its order; nil for one past its limit, which the area writes
// as null.
type coveringExpect struct {
	Cells *[]string `json:"cells"`
}

// coverings are the geohash area's coverings: each circle's covering at a length, within a limit.
func coverings(t *testing.T) vectors.Area {
	t.Helper()
	area := vectors.Require(t, "geohash")
	var found []vectors.Case
	for _, c := range area.Cases {
		var input struct {
			Operation string `json:"operation"`
		}
		if err := json.Unmarshal(c.Input, &input); err != nil {
			t.Fatalf("case %q: its operation: %v", c.Name, err)
		}
		if input.Operation == "covering" {
			found = append(found, c)
		}
	}
	if len(found) == 0 {
		t.Fatal("the geohash area has no coverings")
	}
	area.Cases = found
	return area
}

// The search area is the server's twin of the kit's covering: at the kit's length and within its limit, NewArea
// covers each circle with the kit's cells in the kit's order, and refuses as too wide each circle the kit's covering
// takes past its limit. A query takes each cell a covering makes as near:'s, and looks from a point in it. The kit has
// written the area, so a run without it fails.
func TestCoveringVectors(t *testing.T) {
	parser := newParser(t, query.Limits{})
	coverings(t).Run(t, func(t *testing.T, c vectors.Case) {
		var input coveringInput
		var expect coveringExpect
		c.Decode(t, &input, &expect)
		centre := geohash.Point{Latitude: input.Latitude, Longitude: input.Longitude}
		limits := query.AreaLimits{Cells: input.Limit, Shortest: input.Length, Longest: input.Length}
		area, err := query.NewArea(centre, input.RadiusMeters, limits)
		switch {
		case expect.Cells == nil:
			if !errors.Is(err, query.ErrTooWide) {
				t.Fatalf("NewArea = %d cells, %v; the kit's covering is past its limit, so want ErrTooWide",
					len(area.Cells), err)
			}
			return
		case err != nil:
			t.Fatalf("NewArea: %v", err)
		case !slices.Equal(area.Cells, *expect.Cells):
			t.Fatalf("NewArea covers with %q; the kit with %q", area.Cells, *expect.Cells)
		}
		for _, cell := range *expect.Cells {
			got, err := parser.Parse(searching("near:" + cell))
			if err != nil {
				t.Fatalf("Parse of near:%s: %v", cell, err)
			}
			if got.Near == nil {
				t.Fatalf("Parse of near:%s gives no point", cell)
			}
			if in, err := geohash.Encode(*got.Near, len(cell)); err != nil || in != cell {
				t.Fatalf("near:%s looks from a point in %q, %v", cell, in, err)
			}
		}
	})
}
