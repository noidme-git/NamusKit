package geohash

import "math"

const (
	// ErrBudget is a covering of more cells than its budget allows. A reader asks at a shorter length instead, where
	// fewer, larger cells cover the same circle.
	ErrBudget Error = "geohash: more cells than the budget"
	// ErrRadius is a radius that isn't a distance: below zero, infinite or not a number.
	ErrRadius Error = "geohash: a radius that isn't a distance"
)

// slack is the metre a cell may lie beyond the radius and still count, for rounding.
const slack = 1.0

// Cover gives the cells of one length that cover a circle: every cell that comes within radius metres of the centre,
// the centre's own first, then the rest in the order they're reached going out from it, each cell's neighbours in
// Neighbours' order. A cell within a metre of the circle counts, for rounding.
//
// The budget is the most cells the covering may have, such as the values a relay takes in one filter; Cover refuses a
// covering of more with ErrBudget, so it never does more work than the budget allows. It refuses a centre off the
// globe, a length outside 1 to 12 and a radius below zero, infinite or not a number.
func Cover(centre Point, radius float64, length, budget int) ([]string, error) {
	start, err := Encode(centre, length)
	if err != nil {
		return nil, err
	}
	if !(radius >= 0) || math.IsInf(radius, 1) {
		return nil, ErrRadius
	}
	if budget < 1 {
		return nil, ErrBudget
	}
	found := []string{start}
	seen := map[string]bool{start: true}
	for next := 0; next < len(found); next++ {
		around, _ := Neighbours(found[next])
		for _, cell := range around {
			if seen[cell] {
				continue
			}
			seen[cell] = true
			box, _ := Decode(cell)
			if box.distanceFrom(centre) > radius+slack {
				continue
			}
			if len(found) == budget {
				return nil, ErrBudget
			}
			found = append(found, cell)
		}
	}
	return found, nil
}

// distanceFrom is how far a point is from the nearest point of the box, in metres along the globe: zero inside it.
func (b Box) distanceFrom(point Point) float64 {
	if point.Longitude >= b.West && point.Longitude <= b.East {
		// Due north or south of the box, or in it: the nearest point is on the point's own meridian.
		return Distance(point, Point{Latitude: min(max(point.Latitude, b.South), b.North), Longitude: point.Longitude})
	}
	// To one side: the nearest point is on the western or the eastern edge, a stretch of a meridian, and on a sphere
	// it may lie poleward of the point's own latitude.
	return min(b.distanceToMeridian(point, b.West), b.distanceToMeridian(point, b.East))
}

// distanceToMeridian is how far a point is from the nearest point of the meridian at longitude, between the box's
// south and north edges. Along the whole meridian the distance is least at the foot of the perpendicular from the
// point, at the latitude whose tangent is the point's over the cosine of the longitude between them, and grows away
// from there; so on a stretch the nearest point is the foot when the stretch holds it, and otherwise the nearer end.
func (b Box) distanceToMeridian(point Point, longitude float64) float64 {
	radians := math.Pi / 180
	latitude := point.Latitude * radians
	foot := math.Atan2(math.Sin(latitude), math.Cos(latitude)*math.Cos((longitude-point.Longitude)*radians)) / radians
	nearest := min(Distance(point, Point{Latitude: b.South, Longitude: longitude}),
		Distance(point, Point{Latitude: b.North, Longitude: longitude}))
	if foot >= b.South && foot <= b.North {
		nearest = min(nearest, Distance(point, Point{Latitude: foot, Longitude: longitude}))
	}
	return nearest
}
