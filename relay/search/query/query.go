package query

import (
	"github.com/noidme-git/NamusKit/relay/geohash"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// WordKeys gives the search keys of the words in text, in the order they're written: the keys an index finds a
// document's words by, such as relay/fold's tokens' keys. Parse calls it on each run of plain text and on each quoted
// phrase, so the query's words are keyed as the documents' are. It gives the same keys for the same text, and Parse
// skips an empty key.
type WordKeys func(text string) []string

// Sort is the order a query's results come in, from sort:.
type Sort string

// The orders sort: names.
const (
	// SortRelevance is the most relevant first: the default.
	SortRelevance Sort = "relevance"
	// SortNew is the most recently published first.
	SortNew Sort = "new"
	// SortPriceAscending is the lowest price first.
	SortPriceAscending Sort = "price-asc"
	// SortPriceDescending is the highest price first.
	SortPriceDescending Sort = "price-desc"
	// SortNear is the nearest to near:'s centre first.
	SortNear Sort = "near"
)

// Range is the numbers from Min to Max, both included, from a price: or a spec:'s min..max. An end the query leaves
// out is 0 for Min and +Inf for Max.
type Range struct {
	// Min is the least number in the range.
	Min float64
	// Max is the greatest number in the range.
	Max float64
}

// Spec is one of a document's attributes a query asks for, from spec:name=value or spec:name=min..max: a value the
// attribute has, as written, or a range its number lies in.
type Spec struct {
	// Name is the attribute's name.
	Name string
	// Value is the value the attribute has, as the query writes it; empty when Range is set.
	Value string
	// Range is the range the attribute's number lies in; nil when Value is set.
	Range *Range
}

// Query is a search request as an index reads it: the filter's conditions, and what its search text asks for.
type Query struct {
	// Filter is the request's filter with its search taken out: each of its other conditions still applies (kinds,
	// authors, the tags such as #t, #g and #l, since, until and limit). It shares the filter's lists.
	Filter nostr.Filter
	// Words are the keys of the search text's words, each once, in the order the text first gives them.
	Words []string
	// Phrases are the keys of the search text's quoted phrases of two words or more, each phrase's in order and each
	// phrase once. A phrase of one word is in Words.
	Phrases [][]string
	// Sort is the order the results come in: SortRelevance unless sort: names another.
	Sort Sort
	// Price is the range a result's price lies in, from price:; nil for any price.
	Price *Range
	// Specs are the attributes a result has, from spec:, one for each name.
	Specs []Spec
	// Near is near:'s centre, the middle of its cell, which SortNear sorts by; nil without near:.
	Near *geohash.Point
	// Area is the circle around Near that within: gives, as the cells that cover it; nil without within:.
	Area *Area
	// Include are the statuses an index hides by default that the query asks to see, from include:, such as sold,
	// each once.
	Include []string
	// After is where the previous page ended, from after:; nil for the first page.
	After *Cursor
}
