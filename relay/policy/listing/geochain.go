package listing

import (
	"strings"

	"github.com/noidme-git/NamusKit/relay/geohash"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// BadLengths are a GeoChain's lengths that aren't the shortest and the longest of a cell's, 1 to 12, the shorter
// first: what NewGeoChain refuses, beside NoKinds and BadTag.
const BadLengths strict.Problem = "lengths that aren't a cell's, the shorter first"

// GeoChainConfig configures a GeoChain. Its fields' JSON names are its options' in a profile.
type GeoChainConfig struct {
	// ID names the rule in its chain; "geochain" when it's empty.
	ID string `json:"id"`
	// Kinds are the kinds of the events it reads.
	Kinds []nostr.Kind `json:"kinds"`
	// Lengths are the shortest and the longest cells it takes, from 1 to 12, such as 3 and 6: a cell of length 6 is
	// about a kilometre across, and one of 7, about 150 m, can place a home.
	Lengths [2]int `json:"lengths"`
	// All requires a cell at every length from the shortest to the longest, so a reader asking at any of them finds
	// the event.
	All bool `json:"all"`
	// Tag names the tag that holds the cells; "g" when it's empty.
	Tag string `json:"tag"`
	// Words are its refusals' words; each left empty is the rule's own.
	Words GeoChainWords `json:"words"`
}

// GeoChainWords are a GeoChain's refusals' words.
type GeoChainWords struct {
	// Cell refuses a value that isn't a cell of a length the rule takes: "an area tag isn't a cell of an accepted
	// length".
	Cell string `json:"cell"`
	// Chain refuses cells that aren't one place's: "area tags aren't one place's cells".
	Chain string `json:"chain"`
	// Missing refuses a length with no cell, when the rule requires all: "an area tag is missing at one length".
	Missing string `json:"missing"`
}

// GeoChain is the rule that takes an event's area tags only as one place's cells: each a geohash cell of a length
// from the rule's shortest to its longest, at most one at each length, and each a prefix of the longest; and, when
// the rule requires all, one at every length. A relay matches tags exactly, so an event carries each cell a reader
// may ask for, and this keeps it from carrying more: a listing tagged with fifty places shows up in none of them. It
// refuses, as invalid, at the tag it reads:
//
//   - with "<id>.cell": a value that isn't a cell, in lowercase, of a length the rule takes;
//   - with "<id>.chain": two cells of one length, or one that isn't a prefix of the longest;
//   - with "<id>.missing": a length with no cell, when the rule requires all, as an event with no cell does.
type GeoChain struct {
	rule
	shortest, longest int
	all               bool
	tag               string
	words             GeoChainWords
}

// The words a GeoChain gives when its configuration gives none.
const (
	defaultCellWords    = "an area tag isn't a cell of an accepted length"
	defaultChainWords   = "area tags aren't one place's cells"
	defaultMissingWords = "an area tag is missing at one length"
)

// NewGeoChain makes a GeoChain. It refuses, as a strict.Errors: no kinds (NoKinds, at $.kinds); lengths that aren't
// a cell's, from 1 to 12, the shorter first (BadLengths, at $.lengths); and a tag a reason can't name as its field,
// which is lowercase ASCII letters, digits, "_" and "-" (BadTag, at $.tag).
func NewGeoChain(c GeoChainConfig) (*GeoChain, error) {
	var refusals strict.Collector
	r := newRule(c.ID, "geochain", c.Kinds, &refusals)
	shortest, longest := c.Lengths[0], c.Lengths[1]
	if shortest < 1 || shortest > longest || longest > geohash.MaxLength {
		refusals.Refuse("$.lengths", BadLengths)
	}
	tag := or(c.Tag, "g")
	if (nostr.Reason{Code: nostr.CodeInvalid, Words: "x", Rule: "x", Field: tag}).Validate() != nil {
		refusals.Refuse("$.tag", BadTag)
	}
	if err := refusals.Err(); err != nil {
		return nil, err
	}
	words := GeoChainWords{
		Cell:    or(c.Words.Cell, defaultCellWords),
		Chain:   or(c.Words.Chain, defaultChainWords),
		Missing: or(c.Words.Missing, defaultMissingWords),
	}
	return &GeoChain{rule: r, shortest: shortest, longest: longest, all: c.All, tag: tag, words: words}, nil
}

// Check refuses an event of the rule's kinds whose area tags aren't one place's cells, and has no opinion on any
// other event.
func (r *GeoChain) Check(in policy.Input, _ policy.Facts) (policy.Verdict, bool) {
	if !r.reads(in.Event.Kind) {
		return policy.Verdict{}, false
	}
	var byLength [geohash.MaxLength + 1]string
	longest := ""
	cells := in.Event.TagValues(r.tag)
	for _, cell := range cells {
		switch {
		case !geohash.Valid(cell) || len(cell) < r.shortest || len(cell) > r.longest:
			return r.refuse(r.words.Cell, "cell", r.tag)
		case byLength[len(cell)] != "":
			return r.refuse(r.words.Chain, "chain", r.tag)
		}
		byLength[len(cell)] = cell
		if len(cell) > len(longest) {
			longest = cell
		}
	}
	for _, cell := range cells {
		if !strings.HasPrefix(longest, cell) {
			return r.refuse(r.words.Chain, "chain", r.tag)
		}
	}
	if r.all {
		for length := r.shortest; length <= r.longest; length++ {
			if byLength[length] == "" {
				return r.refuse(r.words.Missing, "missing", r.tag)
			}
		}
	}
	return policy.Verdict{}, false
}
