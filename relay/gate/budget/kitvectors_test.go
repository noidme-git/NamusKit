package budget_test

import (
	"encoding/json"
	"maps"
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

// casesOf are the cases of the kit's area whose input's operation is operation. others are the area's other
// operations, which its other tests read: a case of an operation none of these names fails t, naming the case, so a
// case no test reads can't pass unseen. An area with no case of operation fails t too.
func casesOf(t *testing.T, area, operation string, others ...string) vectors.Area {
	t.Helper()
	read := vectors.Require(t, area)
	operations := append([]string{operation}, others...)
	var found []vectors.Case
	for _, c := range read.Cases {
		var input struct {
			Operation string `json:"operation"`
		}
		if err := json.Unmarshal(c.Input, &input); err != nil {
			t.Fatalf("case %q: its operation: %v", c.Name, err)
		}
		if !slices.Contains(operations, input.Operation) {
			t.Fatalf("case %q: its operation %q is none of the %s area's, %q, so no test reads it", c.Name,
				input.Operation, area, operations)
		}
		if input.Operation == operation {
			found = append(found, c)
		}
	}
	if len(found) == 0 {
		t.Fatalf("the %s area has no %s cases", area, operation)
	}
	read.Cases = found
	return read
}

// coveringsWithCells are the geohash area's coverings that make cells: what an area read asks for in #g. A covering
// past its limit makes none, and a client reads at a coarser length instead. The area's other operations are
// relay/geohash's to check.
func coveringsWithCells(t *testing.T) vectors.Area {
	t.Helper()
	coverings := casesOf(t, "geohash", "covering", "encode", "bounds", "neighbors", "chain")
	coverings.Cases = slices.DeleteFunc(coverings.Cases, func(c vectors.Case) bool {
		var expect struct {
			Cells []string `json:"cells"`
		}
		return json.Unmarshal(c.Expect, &expect) == nil && expect.Cells == nil
	})
	return coverings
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

// areaFilterInput is a read of an area the kit makes filters for: the cover's cells, none for everywhere, the kinds,
// topics and labels, the most values a filter may hold, and the authors, the dates and the limit when the read sets
// them.
type areaFilterInput struct {
	Operation              string   `json:"operation"`
	Cells                  []string `json:"cells"`
	Kinds                  []int    `json:"kinds"`
	Topics                 []string `json:"topics"`
	Labels                 []string `json:"labels"`
	MaximumValuesPerFilter int      `json:"maximumValuesPerFilter"`
	Authors                []string `json:"authors"`
	Since                  *int64   `json:"since"`
	Until                  *int64   `json:"until"`
	Limit                  *int64   `json:"limit"`
}

// areaFilterExpect is the read's filters, in the kit's order, each as a REQ carries it.
type areaFilterExpect struct {
	Filters []json.RawMessage `json:"filters"`
}

// A read budget that publishes the most values a filter holds as the kit was told it, and checks each #g value as a
// cell, takes every read the kit makes of an area: each filter as a REQ carries it, which ParseFilter reads, its cells
// and the values in all its lists within the number. The same read with a cell misspelt, the last cell of its last
// filter that has cells, is refused as no cell; a read of everywhere has none. The kit's list of filters may be longer
// than a relay's max_filters, and a client sends it over as many requests as that needs, so the test leaves the
// filters per request unbounded. The kit has written the area, so a run without it fails. The area's tags cases are
// GeoChain's to check (relay/policy/listing); a case of any other operation fails the test, as no test would read it.
func TestAreaFiltersVectors(t *testing.T) {
	casesOf(t, "area-tags", "filters", "tags").Run(t, func(t *testing.T, c vectors.Case) {
		var input areaFilterInput
		var expect areaFilterExpect
		c.Decode(t, &input, &expect)
		filters := make([]nostr.Filter, len(expect.Filters))
		for index, raw := range expect.Filters {
			filter, err := nostr.ParseFilter(raw)
			if err != nil {
				t.Fatalf("filter %d: ParseFilter: %v", index, err)
			}
			filters[index] = filter
		}
		limits := budget.Limits{ValuesPerFilter: input.MaximumValuesPerFilter, GeohashCells: true}
		if got := limits.Limitation().MaxFilterValues; got != input.MaximumValuesPerFilter {
			t.Fatalf("the budget publishes %d values a filter; the kit was told %d", got, input.MaximumValuesPerFilter)
		}
		b, _ := newBudget(t, limits)
		connection := open(t, b, home)
		if got := connection.Read("area", filters...); got != (budget.Decision{}) {
			t.Fatalf("Read of the kit's %d filters = %+v; want it taken", len(filters), got)
		}
		withCells := -1
		for index, filter := range filters {
			if len(filter.Tags["g"]) > 0 {
				withCells = index
			}
		}
		if withCells < 0 {
			return
		}
		cells := slices.Clone(filters[withCells].Tags["g"])
		last := cells[len(cells)-1]
		cells[len(cells)-1] = last[:len(last)-1] + "a"
		misspelt := slices.Clone(filters)
		misspelt[withCells].Tags = maps.Clone(filters[withCells].Tags)
		misspelt[withCells].Tags["g"] = cells
		if got := connection.Read("area", misspelt...); got.Refusal != budget.NotACell {
			t.Fatalf("Read with a cell misspelt = %+v; want %s", got, budget.NotACell)
		}
	})
}
