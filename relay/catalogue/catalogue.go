// Package catalogue reads a marketplace's catalogue: its categories and their parents, the attributes a listing in
// each gives, and their types, the label namespace a listing's labels are in, the price bands those labels name, the
// price each category takes and its usual prices by currency, and the risk flags and legal tags a category carries.
// One versioned document holds it, in the relay's format below, which phones will read through the operator's
// published document.
//
// A catalogue is JSON, read strictly (package strict):
//
//	{
//	  "v": 1,
//	  "version": 3,
//	  "namespace": "shop",
//	  "priceBands": ["0", "100", "500", "1000"],
//	  "attributes": [
//	    {"name": "year", "type": "year", "min": 1950, "max": 2030},
//	    {"name": "power", "type": "enum", "values": ["corded", "cordless"]},
//	    {"name": "teeth", "type": "int", "min": 1, "max": 120},
//	    {"name": "weight", "type": "bucket",
//	     "buckets": [{"value": "light", "from": 0}, {"value": "heavy", "from": 5000}]},
//	    {"name": "boxed", "type": "flag"}
//	  ],
//	  "categories": [
//	    {"id": "tools", "attributes": [{"name": "power"}], "price": "required",
//	     "bands": [{"currency": "XYZ", "min": "10", "max": "50000"}], "flags": ["sharp"], "legal": ["tool-safety"]},
//	    {"id": "saws", "parent": "tools", "attributes": [{"name": "teeth", "required": true}]}
//	  ]
//	}
//
// "v" is the format, which this package reads only as 1, and "version" is the catalogue's own, a whole number that
// grows with each edition: Parse refuses one older than the edition its reader has in force, so an old copy, sent
// again or restored, never replaces a newer one.
//
// A category is a leaf when no category names it as its parent, and only a leaf takes listings. A listing names its
// leaf and every one of the leaf's ancestors as topics, as a listing's geohash cells name every length, so a reader
// asking for a parent's listings finds its children's. A category takes its ancestors' attributes beside its own, and
// their flags and legal tags; its price need and its bands are its own, or else its nearest ancestor's that gives
// them, and a category that gives neither takes a price as an option. A category's "bands" are the prices it
// usually takes in each currency, its ends included, which a relay holds a listing outside of for review.
//
// A listing gives its attributes' exact values in spec tags, as the kits write them: ["spec", "teeth", "24"]. A
// category's required attributes are those a listing in it gives a spec for (Category.CheckSpecs).
//
// A listing's labels about itself are in the catalogue's namespace, and none is required: they let a relay that
// matches labels exactly find the listing by its price and by its attributes (Category.CheckLabels).
//
//   - A price's labels name the bands its price, or the range from its amount to its upper amount, reaches, as the
//     kits label a listing's price: "price:", its currency, ":" and the band's floor as the catalogue writes it, as in
//     "price:XYZ:500". A band holds the prices from its floor up to the next band's, that floor left out, and the last
//     one every price from its floor up. The floors are the catalogue's "priceBands", in any order, each an amount
//     with no zero ending its decimals; one that names none has the kits' standard bands, from 0, then 1, 2 and 5
//     times each power of ten from 1 to 10,000,000, then 100,000,000; and an empty list labels no price.
//   - An attribute's label is its name and, but for a flag, a colon and its value: "year:2015", "power:cordless",
//     "weight:heavy", "boxed". No attribute is named "price". An enum's value is one of its values; an int's a whole
//     number in decimal, with no leading zero, from its min to its max; a year's four digits within its min and max;
//     and a bucket's one of its buckets' values. A bucket holds the numbers from its "from" up to the next bucket's,
//     so a phone files an exact number under one bucket's label.
//
// Pure value code: no I/O, no clock and no logging. Its refusals are a strict.Errors, each at its JSON path, within
// strict's bounds.
//
// Level: atom.
package catalogue

import (
	"slices"

	"github.com/noidme-git/NamusKit/relay/nip99"
)

// Catalogue is a parsed catalogue. Goroutines may share one: nothing changes it after Parse.
type Catalogue struct {
	version    int
	namespace  string
	categories map[string]*resolved
}

// resolved is a category with what it takes from its ancestors.
type resolved struct {
	Category
	bands      map[string]Band
	attributes map[string]attribute // its own and its ancestors', by name
	required   []string             // the names of the required ones, in the catalogue's order
	priceBands priceBands           // the catalogue's, which every category shares
}

// Category is one category of a catalogue, with what it takes from its ancestors.
type Category struct {
	// ID is the category's identifier: the topic (t) a listing in it carries.
	ID string
	// Chain is the category's ancestors from the top, then the category itself: the topics a listing in it carries.
	Chain []string
	// IsLeaf reports whether the category takes listings: no category has it as its parent.
	IsLeaf bool
	// Price is whether a listing in it gives a price.
	Price PriceNeed
	// Flags are its risk flags and its ancestors', from the top, each once.
	Flags []string
	// Legal are its legal tags and its ancestors', from the top, each once.
	Legal []string

	of *resolved // the category as the catalogue keeps it; nil for the zero Category
}

// PriceNeed is whether a category's listings give a price.
type PriceNeed string

// The price needs.
const (
	// PriceRequired is a category whose listings each give a price.
	PriceRequired PriceNeed = "required"
	// PriceOptional is a category whose listings may give a price: the need of a category whose chain gives none.
	PriceOptional PriceNeed = "optional"
	// PriceNone is a category whose listings give no price, such as things found.
	PriceNone PriceNeed = "none"
)

// Band is the range of prices a category expects in one currency, its ends included.
type Band struct {
	// Min and Max are its lowest and highest amounts.
	Min, Max nip99.Amount
}

// Version is the catalogue's edition.
func (c *Catalogue) Version() int {
	return c.version
}

// Namespace is the namespace (NIP-32) of a listing's labels about itself.
func (c *Catalogue) Namespace() string {
	return c.namespace
}

// Category is the category id; false when the catalogue has none.
func (c *Catalogue) Category(id string) (Category, bool) {
	found, has := c.categories[id]
	if !has {
		return Category{}, false
	}
	category := found.Category
	category.Chain = slices.Clone(category.Chain)
	category.Flags = slices.Clone(category.Flags)
	category.Legal = slices.Clone(category.Legal)
	return category, true
}

// Leaf is the leaf category topics name, as a listing's t tags do: the leaf and every one of its ancestors, in any
// order, each once, and no other topic. It's false for any other topics: a topic the catalogue doesn't have, one
// given twice, a chain with a gap, two leaves, or none.
func (c *Catalogue) Leaf(topics []string) (Category, bool) {
	if len(topics) > maxDepth {
		return Category{}, false // longer than any chain, so no topic list costs more than a chain's
	}
	var leaf *resolved
	for index, topic := range topics {
		found, has := c.categories[topic]
		if !has || slices.Contains(topics[:index], topic) {
			return Category{}, false
		}
		if found.IsLeaf {
			if leaf != nil {
				return Category{}, false
			}
			leaf = found
		}
	}
	// Each topic is the catalogue's, and none repeats: as many as the leaf's chain, all in it, are the chain.
	if leaf == nil || len(topics) != len(leaf.Chain) {
		return Category{}, false
	}
	for _, topic := range topics {
		if !slices.Contains(leaf.Chain, topic) {
			return Category{}, false
		}
	}
	return c.Category(leaf.ID)
}

// Band is the category's band in currency, its own or its nearest ancestor's; false when its chain gives none.
func (c Category) Band(currency string) (Band, bool) {
	if c.of == nil {
		return Band{}, false
	}
	band, found := c.of.bands[currency]
	return band, found
}
