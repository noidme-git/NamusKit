package query

import (
	"errors"

	"github.com/noidme-git/NamusKit/relay/geohash"
)

// Area is a circle a query searches in, as the cells that cover it: near:'s centre and within:'s radius, and every
// cell of one length that comes within the radius of the centre, the centre's own first. An index finds the documents
// tagged with any of the cells, and may then keep only those within the radius.
type Area struct {
	// Centre is the circle's centre.
	Centre geohash.Point
	// Radius is the circle's radius, in metres.
	Radius float64
	// Cells cover the circle: all of one length, the finest the limits allow, with the centre's cell first.
	Cells []string
}

// AreaLimits bound the covering an area takes: at most Cells cells, all of one length from Shortest to Longest.
// The lengths are those the documents a search relay indexes carry, so every cell of a covering is one an index holds.
// A zero field keeps its default.
type AreaLimits struct {
	// Cells is the most cells a covering may hold: DefaultCells by default.
	Cells int `json:"cells"`
	// Shortest is the shortest cell a covering may use: DefaultShortestCell by default.
	Shortest int `json:"shortest"`
	// Longest is the longest cell a covering may use: DefaultLongestCell by default.
	Longest int `json:"longest"`
}

// The area limits' defaults: the values a read budget takes in one filter at most, and the lengths from about 156 km
// across to about 1.2 by 0.6 km, the finest a document's place is published at.
const (
	// DefaultCells is the most cells a covering holds when the limits don't say.
	DefaultCells = 64
	// DefaultShortestCell is the shortest cell a covering uses when the limits don't say.
	DefaultShortestCell = 3
	// DefaultLongestCell is the longest cell a covering uses when the limits don't say.
	DefaultLongestCell = 6
)

// NewArea covers the circle of radius metres around centre with cells of the finest length whose covering holds no
// more cells than the limits allow, trying each length from the longest to the shortest. It refuses with ErrTooWide a
// circle that more than the limits' cells cover even at the shortest length: a client searches that widely with no
// area. It refuses limits it can't use with ErrLimits, and passes on geohash's refusals of a centre off the globe
// (geohash.ErrPoint) and of a radius below zero, infinite or not a number (geohash.ErrRadius).
func NewArea(centre geohash.Point, radius float64, limits AreaLimits) (Area, error) {
	limits, err := limits.resolved()
	if err != nil {
		return Area{}, err
	}
	for length := limits.Longest; length >= limits.Shortest; length-- {
		cells, err := geohash.Cover(centre, radius, length, limits.Cells)
		if errors.Is(err, geohash.ErrBudget) {
			continue
		}
		if err != nil {
			return Area{}, err
		}
		return Area{Centre: centre, Radius: radius, Cells: cells}, nil
	}
	return Area{}, ErrTooWide
}

// resolved gives the limits with each zero field at its default, and refuses with ErrLimits a count below zero, or
// lengths outside geohash's or the shortest over the longest.
func (l AreaLimits) resolved() (AreaLimits, error) {
	l.Cells = orDefault(l.Cells, DefaultCells)
	l.Shortest = orDefault(l.Shortest, DefaultShortestCell)
	l.Longest = orDefault(l.Longest, DefaultLongestCell)
	if l.Cells < 1 || l.Shortest < 1 || l.Longest > geohash.MaxLength || l.Shortest > l.Longest {
		return AreaLimits{}, ErrLimits
	}
	return l, nil
}

// orDefault is value, or fallback when value is zero.
func orDefault(value, fallback int) int {
	if value == 0 {
		return fallback
	}
	return value
}
