package rank

import (
	"math"
	"slices"
	"strconv"
	"strings"

	"github.com/noidme-git/NamusKit/relay/geohash"
	"github.com/noidme-git/NamusKit/relay/search/doc"
)

// Order is how a query's results are ordered: the value its sort: extension names (NIP-50).
type Order string

// The orders.
const (
	// Relevance is the best match first: BM25 times the decay. A query that names no order, or one the Ranker
	// doesn't offer, is in this order.
	Relevance Order = "relevance"
	// Newest is the latest published first.
	Newest Order = "new"
	// PriceAscending is the lowest price first, as amounts compare, whatever their currencies; a document with no
	// price comes after every one with a price.
	PriceAscending Order = "price-asc"
	// PriceDescending is the highest price first; a document with no price comes after every one with a price.
	PriceDescending Order = "price-desc"
	// Nearest is the nearest to the query's centre first, by the centre of each document's finest cell; a document
	// with no cell comes after every one with a cell, and a query with no centre is in relevance order.
	Nearest Order = "near"
)

// isKnown reports whether the order is one of the orders.
func (o Order) isKnown() bool {
	switch o {
	case Relevance, Newest, PriceAscending, PriceDescending, Nearest:
		return true
	}
	return false
}

// offered is order when the Ranker offers it, and else Relevance.
func (r Ranker) offered(order Order) Order {
	if slices.Contains(r.params.Orders, order) {
		return order
	}
	return Relevance
}

// value is d's Value in the order q asks for, s holding its relevance's parts and its published date.
func (r Ranker) value(d doc.Doc, q Request, s Score) float64 {
	switch r.offered(q.Order) {
	case Newest:
		return float64(s.Published)
	case PriceAscending:
		return -price(d)
	case PriceDescending:
		if p := price(d); !math.IsInf(p, 0) {
			return p
		}
		return math.Inf(-1)
	case Nearest:
		if q.Centre != nil {
			return -distance(d, *q.Centre)
		}
	}
	return r.relevance(s.BM25, d.Published)
}

// price is d's price's amount, or plus infinity when it has none, so that it comes last both ways.
func price(d doc.Doc) float64 {
	if d.Price.IsZero() {
		return math.Inf(1)
	}
	amount, err := strconv.ParseFloat(d.Price.Amount.String(), 64)
	if err != nil {
		return math.Inf(1)
	}
	return amount
}

// distance is how far d is from centre, in kilometres: from the centre of its finest cell, the first of its longest;
// plus infinity when it has no cell.
func distance(d doc.Doc, centre geohash.Point) float64 {
	finest := ""
	for _, cell := range d.Cells {
		if len(cell) > len(finest) {
			finest = cell
		}
	}
	box, err := geohash.Decode(finest)
	if err != nil {
		return math.Inf(1)
	}
	return geohash.Distance(centre, box.Centre()) / 1000
}

// Compare compares two scores in their order: -1 when a comes before b, +1 when after, and 0 only when they're the
// same place: the higher Value first, then the later Published, then the lower ID.
func Compare(a, b Score) int {
	switch {
	case a.Value != b.Value:
		if a.Value > b.Value {
			return -1
		}
		return 1
	case a.Published != b.Published:
		if a.Published > b.Published {
			return -1
		}
		return 1
	}
	return strings.Compare(a.ID, b.ID)
}
