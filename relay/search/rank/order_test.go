package rank_test

import (
	"fmt"
	"math"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/geohash"
	"github.com/noidme-git/NamusKit/relay/nip99"
	"github.com/noidme-git/NamusKit/relay/search/doc"
	"github.com/noidme-git/NamusKit/relay/search/rank"
)

// id is the made-up ID of document n.
func id(n int) string {
	return fmt.Sprintf("%064x", n)
}

// order gives the IDs of docs in r's order for request, at now.
func order(r rank.Ranker, docs []doc.Doc, request rank.Request, now time.Time) []string {
	scores := make([]rank.Score, len(docs))
	for index, d := range docs {
		scores[index] = r.Score(d, request, stats(), now)
	}
	slices.SortFunc(scores, rank.Compare)
	ids := make([]string, len(scores))
	for index, s := range scores {
		ids[index] = s.ID
	}
	return ids
}

// priced is the drill as document n, published age before now, at price amount in XYZ, or with no price for "".
func priced(t *testing.T, n int, now time.Time, age time.Duration, amount string) doc.Doc {
	t.Helper()
	d := aged(drill(), now, age)
	d.ID = id(n)
	if amount != "" {
		a, err := nip99.ParseAmount(amount)
		if err != nil {
			t.Fatalf("ParseAmount(%q): %v", amount, err)
		}
		d.Price = nip99.Price{Amount: a, Currency: "XYZ"}
	}
	return d
}

// placed is the drill as document n, published age before now, with the cells of lengths 3 to 6 that hold point, or
// none for nil.
func placed(t *testing.T, n int, now time.Time, age time.Duration, point *geohash.Point) doc.Doc {
	t.Helper()
	d := aged(drill(), now, age)
	d.ID = id(n)
	if point != nil {
		cell, err := geohash.Encode(*point, 6)
		if err != nil {
			t.Fatal(err)
		}
		if d.Cells, err = geohash.Chain(cell, 3); err != nil {
			t.Fatal(err)
		}
	}
	return d
}

func TestEachOrder(t *testing.T) {
	now := published.Add(30 * day)
	centre := geohash.Point{Latitude: 12.9716, Longitude: 77.5946}
	close := geohash.Point{Latitude: 12.9750, Longitude: 77.5946} // about 0.4 km north
	far := geohash.Point{Latitude: 12.9900, Longitude: 77.5946}   // about 2 km north, in the same length-3 cell
	for _, p := range []geohash.Point{close, far} {
		if a, _ := geohash.Encode(centre, 3); a != func() string { b, _ := geohash.Encode(p, 3); return b }() {
			t.Fatalf("the places aren't in the centre's length-3 cell")
		}
	}
	prices := []doc.Doc{priced(t, 1, now, day, "1500.50"), priced(t, 2, now, 2*day, "99"),
		priced(t, 3, now, 3*day, ""), priced(t, 4, now, 4*day, "20000"), priced(t, 5, now, 5*day, "1500.5")}
	// The farther place is published later and has the lower ID, so only its finest cell puts it second.
	places := []doc.Doc{placed(t, 9, now, 2*day, &close), placed(t, 8, now, day, &far), placed(t, 7, now, 0, nil)}
	only := params()
	only.Orders = []rank.Order{rank.Relevance}
	tests := []struct {
		name    string
		params  rank.Params
		docs    []doc.Doc
		request rank.Request
		want    []string
	}{
		{"new: the latest published first", params(), prices, rank.Request{Order: rank.Newest},
			[]string{id(1), id(2), id(3), id(4), id(5)}},
		{"price-asc: the lowest first, an equal one by date, none last", params(), prices,
			rank.Request{Order: rank.PriceAscending}, []string{id(2), id(1), id(5), id(4), id(3)}},
		{"price-desc: the highest first, none last", params(), prices, rank.Request{Order: rank.PriceDescending},
			[]string{id(4), id(1), id(5), id(2), id(3)}},
		{"near: the nearest finest cell first, no cell last", params(), places,
			rank.Request{Order: rank.Nearest, Centre: &centre}, []string{id(9), id(8), id(7)}},
		{"near with no centre: relevance", params(), places, rank.Request{Order: rank.Nearest,
			Words: []string{"drill"}}, []string{id(7), id(8), id(9)}},
		{"an order not offered: relevance", only, prices, rank.Request{Order: rank.PriceAscending,
			Words: []string{"drill"}}, []string{id(1), id(2), id(3), id(4), id(5)}},
		{"an unknown order: relevance", params(), prices, rank.Request{Order: "random", Words: []string{"drill"}},
			[]string{id(1), id(2), id(3), id(4), id(5)}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := order(newRanker(t, test.params), test.docs, test.request, now); !slices.Equal(got, test.want) {
				t.Errorf("got  %v\nwant %v", got, test.want)
			}
		})
	}
}

func TestNearestValueIsMinusTheDistanceInKilometres(t *testing.T) {
	now := published.Add(30 * day)
	d := placed(t, 1, now, day, &geohash.Point{Latitude: 12.9900, Longitude: 77.5946})
	box, err := geohash.Decode(d.Cells[len(d.Cells)-1])
	if err != nil {
		t.Fatal(err)
	}
	// The centre is due south of the finest cell's centre, so the distance is the arc along their meridian: the
	// difference in latitude, in radians, times the Earth's mean radius, 6371.0088 km.
	centre := geohash.Point{Latitude: 12.9716, Longitude: box.Centre().Longitude}
	want := (box.Centre().Latitude - centre.Latitude) * math.Pi / 180 * 6371.0088
	got := newRanker(t, params()).Score(d, rank.Request{Order: rank.Nearest, Centre: &centre}, stats(), now)
	if math.Abs(-got.Value-want) > 1e-9*want {
		t.Errorf("got value %v, want minus %v km", got.Value, want)
	}
}
