// Package rank orders a search relay's results (S-3): a Ranker scores each document a query finds, and Compare puts
// the scores in order, the first result first.
//
// In relevance order, the default, a document's score is BM25 over its weighted fields (BM25F: each field's count of
// a word weighed, and normalised by the field's length against its average, then saturated), times a decay on when
// it was published: its published date, never its created_at, halving every half-life, so an edit never makes a
// listing newer. A document with no published date counts as published at the zero Time, the earliest a time.Time
// holds: it comes after every dated match, and the better of two such matches first. Other orders put the newest
// first, the cheapest or the dearest, or the nearest to a query's centre.
// Whatever the order, a tie goes to the later published, then to the lower ID, so every order is total and the same
// on every run.
//
// Every parameter a score uses is in Params, from the search profile, and Explain gives them as data, so the operator
// can publish how results are ranked. There's no paid weight: nothing about a document's author, or what it paid,
// moves it. A paid placement, if an app ever has one, is a separate labelled slot.
//
// Pure value code: no I/O, no clock (the time comes in as a value) and no logging.
//
// Level: atom.
package rank

import (
	"maps"
	"math"
	"slices"
	"strconv"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/geohash"
	"github.com/noidme-git/NamusKit/relay/search/doc"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// Params are a ranking's parameters, as a search profile gives them.
type Params struct {
	// Weights are how much a word counts in each field: title 3, summary 2, and so on.
	Weights map[doc.Field]float64 `json:"weights"`
	// K1 is how soon BM25's count of a word saturates: the higher, the more each further time a word is found counts.
	K1 float64 `json:"k1"`
	// B is how much a field's length tempers its counts: 0 not at all, 1 fully.
	B float64 `json:"b"`
	// HalfLife is how long a document's decay takes to halve.
	HalfLife config.Duration `json:"halfLife"`
	// Orders are the orders the Ranker offers, relevance among them.
	Orders []Order `json:"orders"`
}

// Ranker scores documents by its Params. Goroutines may share one: nothing changes it after New.
type Ranker struct {
	params Params
}

// largest is the most a weight or k1 may be: far above any useful value, and low enough that no score overflows.
const largest = 1e6

// New makes a Ranker with params. It refuses, as a strict.Errors, every fault they have at once, each at its JSON
// path: a field with no weight (NoWeight), a weight for a field no document has (UnknownField), a weight that isn't a
// number above zero, up to a million (BadWeight), and so for k1 (BadK1), a b that isn't a number from 0 to 1 (BadB),
// a half-life of zero (NoHalfLife), an unknown order (UnknownOrder) or one given twice (Repeated), and orders without
// relevance (NoRelevance).
func New(params Params) (Ranker, error) {
	var refusals strict.Collector
	for _, field := range doc.Fields() {
		weight, isGiven := params.Weights[field]
		switch at := "$.weights." + string(field); {
		case !isGiven:
			refusals.Refuse(at, NoWeight)
		case !(weight > 0 && weight <= largest):
			refusals.Refuse(at, BadWeight)
		}
	}
	for field := range params.Weights {
		if !slices.Contains(doc.Fields(), field) {
			refusals.Refuse("$.weights", UnknownField)
			break
		}
	}
	if !(params.K1 > 0 && params.K1 <= largest) {
		refusals.Refuse("$.k1", BadK1)
	}
	if !(params.B >= 0 && params.B <= 1) {
		refusals.Refuse("$.b", BadB)
	}
	if params.HalfLife <= 0 {
		refusals.Refuse("$.halfLife", NoHalfLife)
	}
	for index, order := range params.Orders {
		switch at := "$.orders[" + strconv.Itoa(index) + "]"; {
		case !order.isKnown():
			refusals.Refuse(at, UnknownOrder)
		case slices.Contains(params.Orders[:index], order):
			refusals.Refuse(at, Repeated)
		}
	}
	if !slices.Contains(params.Orders, Relevance) {
		refusals.Refuse("$.orders", NoRelevance)
	}
	if err := refusals.Err(); err != nil {
		return Ranker{}, err
	}
	params.Weights = maps.Clone(params.Weights)
	params.Orders = slices.Clone(params.Orders)
	return Ranker{params: params}, nil
}

// Stats are what BM25 knows of the documents a Ranker ranks among: how many there are, how many hold each of a
// query's words, and how long each field is on average. An index gives them, for the documents it holds.
type Stats struct {
	// Docs is how many documents there are.
	Docs int
	// Frequencies gives, for each of a query's word keys, how many documents hold it in any field; a key it doesn't
	// give is held by none.
	Frequencies map[string]int
	// Lengths gives each field's average length, in words; a field it doesn't give, or gives as no number above
	// zero, normalises no counts.
	Lengths map[doc.Field]float64
}

// Request is what a query asks of a ranking.
type Request struct {
	// Words are the keys of the query's words, as its parser keys them: query.Query's words and its phrases' words.
	// Each counts once, however often it's given.
	Words []string
	// Order is the order the query asks for; an order the Ranker doesn't offer, or none, is Relevance.
	Order Order
	// Centre is the point Nearest orders by: near:'s centre; nil without near:.
	Centre *geohash.Point
}

// Score is a document's place in a query's order, and the parts of its relevance.
type Score struct {
	// Value is the document's value in the order: the higher, the sooner it comes. In relevance order it's the
	// logarithm of BM25 times Decay, plus a term that grows with the time, the same for every document at once, so a
	// document's Value doesn't change as time passes: a cursor made from it still marks the same place a minute
	// later. It's worked in logarithms, so it keeps the order of matches whose Decay is too small for a float64; and
	// it's minus infinity when nothing matches. In the other orders it's the published date in seconds (Newest), minus
	// or plus the price's amount (PriceAscending, PriceDescending), or minus the distance in kilometres (Nearest);
	// minus infinity for a document with no price or no cell.
	Value float64
	// BM25 is the document's BM25 for the query's words.
	BM25 float64
	// Decay is how much its age tempers its relevance now: 1 when just published, a half after one half-life, and
	// next to nothing for a document with no published date, which counts as published at the zero Time.
	Decay float64
	// Published is the document's published date, in seconds since 1970 began, which breaks a tie in Value; a
	// document with no published date gives the zero Time's, before every other.
	Published int64
	// ID is the document's ID, which breaks a tie in Value and Published: the lower first.
	ID string
}

// Score scores d for a query, at now.
func (r Ranker) Score(d doc.Doc, q Request, stats Stats, now time.Time) Score {
	s := Score{
		BM25:      r.bm25(d, distinct(q.Words), stats),
		Decay:     r.decay(d.Published, now),
		Published: d.Published.Unix(),
		ID:        d.ID,
	}
	s.Value = r.value(d, q, s)
	return s
}

// relevance is a document's value in relevance order, BM25 × the decay, as a value that doesn't change as time
// passes: the decay at now is 2^((published − now) / halfLife), so ln(BM25 × decay) is ln BM25 + ln 2 × published /
// halfLife, less ln 2 × now / halfLife, which is the same for every document at once and so is left out. It's minus
// infinity, after every match, when nothing matches: ln 0.
func (r Ranker) relevance(bm25 float64, published time.Time) float64 {
	return math.Log(bm25) + math.Ln2*seconds(published)/time.Duration(r.params.HalfLife).Seconds()
}

// bm25 is d's BM25F for terms: for each term, its count in each field, weighed, and divided by the field's length
// normaliser, (1 − b) + b × length / average; their sum x, saturated as x × (k1 + 1) / (x + k1); times the term's
// idf, ln(1 + (N − n + 0.5) / (n + 0.5)) for N documents, n of which hold it, which is above zero however many do.
// It sums the terms in the order given and the fields in doc.Fields' order, so a score is the same on every run.
func (r Ranker) bm25(d doc.Doc, terms []string, stats Stats) float64 {
	fields := doc.Fields()
	counts := make([][]float64, len(terms)) // each term's count in each field
	position := make(map[string]int, len(terms))
	for index, term := range terms {
		counts[index] = make([]float64, len(fields))
		position[term] = index
	}
	for f, field := range fields {
		for _, word := range d.Words[field] {
			if index, isTerm := position[word]; isTerm {
				counts[index][f]++
			}
		}
	}
	documents := float64(max(stats.Docs, 0))
	total := 0.0
	for index, term := range terms {
		x := 0.0
		for f, field := range fields {
			if counts[index][f] == 0 {
				continue
			}
			ratio := 1.0
			if average := stats.Lengths[field]; average > 0 && !math.IsInf(average, 0) {
				ratio = float64(len(d.Words[field])) / average
			}
			x += r.params.Weights[field] * counts[index][f] / (1 - r.params.B + r.params.B*ratio)
		}
		if x == 0 {
			continue
		}
		holding := min(float64(max(stats.Frequencies[term], 0)), documents)
		idf := math.Log(1 + (documents-holding+0.5)/(holding+0.5))
		total += idf * x * (r.params.K1 + 1) / (x + r.params.K1)
	}
	return total
}

// decay is how much a document published at published has decayed by now: it halves every half-life.
func (r Ranker) decay(published, now time.Time) float64 {
	return math.Exp2((seconds(published) - seconds(now)) / time.Duration(r.params.HalfLife).Seconds())
}

// seconds is t in seconds since 1970 began, as far back as the zero Time, which time.Time.Sub can't reach: it gives
// no span longer than 292 years.
func seconds(t time.Time) float64 {
	return float64(t.Unix()) + float64(t.Nanosecond())/1e9
}

// distinct is words without empty ones, each once, in the order they're first given.
func distinct(words []string) []string {
	var terms []string
	for _, word := range words {
		if word != "" && !slices.Contains(terms, word) {
			terms = append(terms, word)
		}
	}
	return terms
}
