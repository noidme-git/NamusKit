package budget_test

import (
	"encoding/json"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/gate/budget"
	"github.com/noidme-git/NamusKit/relay/nostr"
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

// coveringExpect is the cells of the kit's covering, in its order.
type coveringExpect struct {
	Cells []string `json:"cells"`
}

// coveringsWithCells are the geohash area's coverings that make cells: what an area read asks for in #g. A covering
// past its limit makes none, and a client reads at a coarser length instead.
func coveringsWithCells(t *testing.T) vectors.Area {
	t.Helper()
	area := vectors.Require(t, "geohash")
	var coverings []vectors.Case
	for _, c := range area.Cases {
		var input struct {
			Operation string `json:"operation"`
		}
		var expect struct {
			Cells []string `json:"cells"`
		}
		if err := json.Unmarshal(c.Input, &input); err != nil {
			t.Fatalf("case %q: its operation: %v", c.Name, err)
		}
		if err := json.Unmarshal(c.Expect, &expect); err != nil {
			t.Fatalf("case %q: its cells: %v", c.Name, err)
		}
		if input.Operation == "covering" && expect.Cells != nil {
			coverings = append(coverings, c)
		}
	}
	if len(coverings) == 0 {
		t.Fatal("the geohash area has no covering that makes cells")
	}
	area.Cases = coverings
	return area
}

// areaReadLimits are the design's read budget: each #g value a cell, and 64 values a filter, the most a covering's
// limit of 40 cells leaves room under for its kinds and topics.
var areaReadLimits = budget.Limits{ValuesPerFilter: 64, GeohashCells: true}

// The read budget takes a read of every covering the kit makes, its cells in #g with a kind, and checks each of its
// cells: the same read with its last cell's last letter an a, which geohash's alphabet leaves out, is refused as no
// cell. The kit has written the area, so a run without it fails.
func TestCoveringCellsVectors(t *testing.T) {
	coveringsWithCells(t).Run(t, func(t *testing.T, c vectors.Case) {
		var input coveringInput
		var expect coveringExpect
		c.Decode(t, &input, &expect)
		b, _ := newBudget(t, areaReadLimits)
		connection := open(t, b, home)
		read := nostr.Filter{Kinds: []nostr.Kind{30402}, Tags: map[string][]string{"g": expect.Cells}}
		if got := connection.Read("area", read); got != (budget.Decision{}) {
			t.Fatalf("Read of the covering's %d cells = %+v; want it taken", len(expect.Cells), got)
		}
		misspelt := slices.Clone(expect.Cells)
		last := misspelt[len(misspelt)-1]
		misspelt[len(misspelt)-1] = last[:len(last)-1] + "a"
		read.Tags = map[string][]string{"g": misspelt}
		if got := connection.Read("area", read); got.Refusal != budget.NotACell {
			t.Fatalf("Read with the last cell misspelt = %+v; want %s", got, budget.NotACell)
		}
	})
}
