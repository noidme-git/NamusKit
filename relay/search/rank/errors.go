package rank

import "github.com/noidme-git/NamusKit/relay/strict"

// What New refuses Params with, each at its JSON path in the Params, as a search profile gives them. None repeats a
// value.
const (
	// NoWeight is a field with no weight.
	NoWeight strict.Problem = "a field with no weight"
	// UnknownField is a weight for a field no document has.
	UnknownField strict.Problem = "a weight for a field no document has"
	// BadWeight is a weight that isn't a number above zero, up to a million.
	BadWeight strict.Problem = "a weight that isn't a number above zero, up to a million"
	// BadK1 is a k1 that isn't a number above zero, up to a million.
	BadK1 strict.Problem = "a k1 that isn't a number above zero, up to a million"
	// BadB is a b that isn't a number from 0 to 1.
	BadB strict.Problem = "a b that isn't a number from 0 to 1"
	// NoHalfLife is a half-life of zero, in which every document decays at once.
	NoHalfLife strict.Problem = "a half-life of zero"
	// UnknownOrder is an order other than relevance, new, price-asc, price-desc and near.
	UnknownOrder strict.Problem = "an order other than relevance, new, price-asc, price-desc and near"
	// Repeated is an order given twice.
	Repeated strict.Problem = "given twice"
	// NoRelevance is orders without relevance, the order of a query that names none.
	NoRelevance strict.Problem = "orders without relevance, the order of a query that names none"
)
