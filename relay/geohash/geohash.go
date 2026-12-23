// Package geohash reads and writes geohash cells: the strings of 1 to 12 characters that name a box on the globe, each
// character dividing its parent's box into 32. A cell's prefixes are the boxes around it, so a relay that matches
// tags exactly can find a place at any length its events carry.
//
// Level: atom.
package geohash

import (
	"math"
	"strings"
)

// alphabet is geohash's base 32, without a, i, l and o.
const alphabet = "0123456789bcdefghjkmnpqrstuvwxyz"

// MaxLength is the longest cell: 60 bits, a box a few centimetres across.
const MaxLength = 12

// earthRadius is the Earth's mean radius in metres, as the IUGG gives it.
const earthRadius = 6_371_008.8

// Error is a refusal of this package's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

const (
	// ErrLength is a cell length outside 1 to 12, or outside the cell a chain is made from.
	ErrLength Error = "geohash: a length outside the cell's or 1 to 12"
	// ErrPoint is a point off the globe: a latitude outside -90 to 90 or a longitude outside -180 to 180.
	ErrPoint Error = "geohash: a point off the globe"
	// ErrCell is a string that isn't a cell: 1 to 12 characters of the alphabet, in lower case.
	ErrCell Error = "geohash: not a cell"
)

// Point is a place on the globe, in degrees: north and east are positive.
type Point struct {
	Latitude, Longitude float64
}

// Box is the part of the globe a cell names: its edges' latitudes and longitudes, in degrees.
type Box struct {
	South, West, North, East float64
}

// Centre is the point halfway between the box's edges.
func (b Box) Centre() Point {
	return Point{Latitude: (b.South + b.North) / 2, Longitude: (b.West + b.East) / 2}
}

// Encode gives the cell of length characters that holds the point. A point on an edge between cells is in the cell
// north or east of it, except on the north pole and the 180th meridian, which are in the last cells.
func Encode(point Point, length int) (string, error) {
	if length < 1 || length > MaxLength {
		return "", ErrLength
	}
	if !(point.Latitude >= -90 && point.Latitude <= 90) || !(point.Longitude >= -180 && point.Longitude <= 180) {
		return "", ErrPoint
	}
	south, north, west, east := -90.0, 90.0, -180.0, 180.0
	cell := make([]byte, length)
	for index := range cell {
		var value byte
		for bit := range 5 {
			value <<= 1
			if (index*5+bit)%2 == 0 {
				if middle := (west + east) / 2; point.Longitude >= middle {
					value |= 1
					west = middle
				} else {
					east = middle
				}
			} else {
				if middle := (south + north) / 2; point.Latitude >= middle {
					value |= 1
					south = middle
				} else {
					north = middle
				}
			}
		}
		cell[index] = alphabet[value]
	}
	return string(cell), nil
}

// Valid reports whether text is a cell: 1 to 12 characters of the geohash alphabet, in lower case.
func Valid(text string) bool {
	if len(text) < 1 || len(text) > MaxLength {
		return false
	}
	for index := range len(text) {
		if strings.IndexByte(alphabet, text[index]) < 0 {
			return false
		}
	}
	return true
}

// Decode gives the box a cell names.
func Decode(cell string) (Box, error) {
	if !Valid(cell) {
		return Box{}, ErrCell
	}
	column, row, columns, rows := grid(cell)
	width, height := 360/float64(columns), 180/float64(rows)
	west, south := -180+float64(column)*width, -90+float64(row)*height
	return Box{South: south, West: west, North: south + height, East: west + width}, nil
}

// Neighbours gives the cells of the same length around a cell, clockwise from the north: north, north-east, east,
// south-east, south, south-west, west and north-west. East and west go on across the 180th meridian; what lies beyond
// a pole is left out, so a cell on a pole's edge has five.
func Neighbours(cell string) ([]string, error) {
	if !Valid(cell) {
		return nil, ErrCell
	}
	column, row, columns, rows := grid(cell)
	around := make([]string, 0, 8)
	for _, step := range [8][2]int64{{0, 1}, {1, 1}, {1, 0}, {1, -1}, {0, -1}, {-1, -1}, {-1, 0}, {-1, 1}} {
		next := int64(row) + step[1]
		if next < 0 || next >= int64(rows) {
			continue
		}
		east := (int64(column) + step[0] + int64(columns)) % int64(columns)
		around = append(around, cellAt(uint64(east), uint64(next), len(cell)))
	}
	return around, nil
}

// Chain gives each prefix of a cell from the shortest length to the cell's own, shortest first: the cells, one at
// each length, that hold the cell. It refuses a shortest length below 1 or over the cell's.
func Chain(cell string, shortest int) ([]string, error) {
	if !Valid(cell) {
		return nil, ErrCell
	}
	if shortest < 1 || shortest > len(cell) {
		return nil, ErrLength
	}
	chain := make([]string, 0, len(cell)-shortest+1)
	for length := shortest; length <= len(cell); length++ {
		chain = append(chain, cell[:length])
	}
	return chain, nil
}

// Distance is the great-circle distance between two points in metres, on a sphere of the Earth's mean radius,
// 6371008.8 m. It's within about half a percent of the distance on the Earth's own shape.
func Distance(from, to Point) float64 {
	radians := math.Pi / 180
	northward := (to.Latitude - from.Latitude) * radians
	eastward := (to.Longitude - from.Longitude) * radians
	sine := math.Sin(northward / 2)
	sideways := math.Sin(eastward / 2)
	haversine := sine*sine + math.Cos(from.Latitude*radians)*math.Cos(to.Latitude*radians)*sideways*sideways
	return 2 * earthRadius * math.Asin(math.Sqrt(min(1, haversine)))
}

// grid reads a valid cell as its column and row in the grid of cells of its length, west to east and south to north
// from zero, with the grid's numbers of columns and rows. Longitude takes a cell's first bit and every other one
// after it.
func grid(cell string) (column, row, columns, rows uint64) {
	columns, rows = 1, 1
	for index := range len(cell) {
		value := uint64(strings.IndexByte(alphabet, cell[index]))
		for bit := range 5 {
			set := value >> (4 - bit) & 1
			if (index*5+bit)%2 == 0 {
				column, columns = column<<1|set, columns<<1
			} else {
				row, rows = row<<1|set, rows<<1
			}
		}
	}
	return column, row, columns, rows
}

// cellAt is the cell of length characters at a column and row of its grid.
func cellAt(column, row uint64, length int) string {
	bits := 5 * length
	columnBits, rowBits := (bits+1)/2, bits/2
	cell := make([]byte, length)
	for index := range cell {
		var value byte
		for bit := range 5 {
			var set uint64
			if (index*5+bit)%2 == 0 {
				columnBits--
				set = column >> columnBits & 1
			} else {
				rowBits--
				set = row >> rowBits & 1
			}
			value = value<<1 | byte(set)
		}
		cell[index] = alphabet[value]
	}
	return string(cell)
}
