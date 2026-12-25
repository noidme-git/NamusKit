package rank

import (
	"slices"
	"time"

	"github.com/noidme-git/NamusKit/relay/search/doc"
)

// Explanation is how a Ranker ranks, as data: every parameter a score uses, so an operator can publish how results
// are ranked, such as in its relay's NIP-11 document.
type Explanation struct {
	// Weights are each field's weight, in doc.Fields' order.
	Weights []Weight `json:"weights"`
	// K1 is how soon BM25's count of a word saturates.
	K1 float64 `json:"k1"`
	// B is how much a field's length tempers its counts, from 0 to 1.
	B float64 `json:"b"`
	// Recency is the date the decay reads: "published_at", never created_at.
	Recency string `json:"recency"`
	// HalfLifeSeconds is how long the decay takes to halve, in seconds.
	HalfLifeSeconds int64 `json:"halfLifeSeconds"`
	// Orders are the orders the Ranker offers.
	Orders []Order `json:"orders"`
	// Ties are what breaks a tie in an order, in turn: "published_at", the later first, then "id", the lower first.
	Ties []string `json:"ties"`
}

// Weight is one field's weight.
type Weight struct {
	// Field is the field.
	Field doc.Field `json:"field"`
	// Weight is how much a word in it counts.
	Weight float64 `json:"weight"`
}

// The parts of the explanation that are the same for every Ranker.
const (
	// recency is the date the decay reads.
	recency = "published_at"
	// laterPublished and lowerID break a tie, in turn.
	laterPublished, lowerID = "published_at", "id"
)

// Explain gives the Ranker's parameters as data.
func (r Ranker) Explain() Explanation {
	weights := make([]Weight, 0, len(doc.Fields()))
	for _, field := range doc.Fields() {
		weights = append(weights, Weight{Field: field, Weight: r.params.Weights[field]})
	}
	return Explanation{
		Weights:         weights,
		K1:              r.params.K1,
		B:               r.params.B,
		Recency:         recency,
		HalfLifeSeconds: int64(time.Duration(r.params.HalfLife) / time.Second),
		Orders:          slices.Clone(r.params.Orders),
		Ties:            []string{laterPublished, lowerID},
	}
}
