package index

import (
	"slices"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/search/doc"
	"github.com/noidme-git/NamusKit/relay/search/query"
)

// find gives the documents that meet every condition of q, and how many postings it scanned: those of the lists
// it takes its candidates from, the narrowest of q's. It refuses with ErrTooCostly, scanning none, when those lists
// hold more postings than the limit.
func (x *Index) find(q query.Query) ([]*entry, int, error) {
	words := lookups(q)
	lists := x.narrowest(q, words)
	scanned := postingsIn(lists)
	if scanned > x.limits.Postings {
		return nil, 0, ErrTooCostly
	}
	filter := conditionsOf(q.Filter)
	var found []*entry
	for _, e := range joined(lists) {
		if x.matches(e, q, words, filter) {
			found = append(found, e)
		}
	}
	return found, scanned, nil
}

// narrowest gives the lists whose documents, joined, hold every document q can find, with the fewest postings (a
// posting is one document in one list): the postings of one of its words, the lists of one of its tag conditions'
// values, those of its area's cells, the list of the value one of its specs names, or the documents priced in its
// range; or every document held, when it has none of these. It counts their postings without joining them, so only
// the lists it gives are read.
func (x *Index) narrowest(q query.Query, words []string) [][]*entry {
	narrowest := [][]*entry{x.all}
	fewest := len(x.all)
	consider := func(lists ...[]*entry) {
		if count := postingsIn(lists); count < fewest {
			narrowest, fewest = lists, count
		}
	}
	for _, word := range words {
		consider(x.words[word])
	}
	for name, values := range q.Filter.Tags {
		consider(x.tagged(name, values)...)
	}
	if q.Area != nil {
		consider(listsOf(x.cells, q.Area.Cells)...)
	}
	for _, spec := range q.Specs {
		if spec.Range == nil {
			consider(x.labels[label{name: spec.Name, value: spec.Value, hasValue: true}])
		}
	}
	if q.Price != nil {
		consider(x.pricedIn(*q.Price))
	}
	return narrowest
}

// tagged gives the lists of the documents with each of values among their tags named name: their topics (t), cells
// (g) or labels in the namespace (l). A document keeps no other tag, so for another name there are none.
func (x *Index) tagged(name string, values []string) [][]*entry {
	switch name {
	case "t":
		return listsOf(x.topics, values)
	case "g":
		return listsOf(x.cells, values)
	case "l":
		labels := make([]label, len(values))
		for index, value := range values {
			labels[index] = labelOf(value)
		}
		return listsOf(x.labels, labels)
	}
	return nil
}

// matches reports whether e meets every condition of q: it isn't hidden, or q includes its status; its fields hold
// each of words, q's lookups, and each of q's phrases in a row in one field; it meets filter, q's filter's
// conditions; it lies in q's area, its price in q's range, and its labels give what q's specs ask.
func (x *Index) matches(e *entry, q query.Query, words []string, filter conditions) bool {
	if e.doc.Hidden && !slices.Contains(q.Include, e.doc.Status) {
		return false
	}
	for _, word := range words {
		if !x.words[word].holds(e) {
			return false
		}
	}
	for _, phrase := range q.Phrases {
		if !hasPhrase(e.doc, phrase) {
			return false
		}
	}
	return filter.meet(e.doc) && inArea(e.doc, q.Area) && inPrice(e, q.Price) && hasSpecs(e.doc, q.Specs)
}

// inPrice reports whether e's price lies in r, or there's no range.
func inPrice(e *entry, r *query.Range) bool {
	return r == nil || e.priced && within(e.price, *r)
}

// conditions are a filter's conditions with its lists read once into sets, so checking a document costs no more
// than its own values, however many the filter lists: what a query costs stays the postings it scans.
type conditions struct {
	ids, authors map[string]bool            // nil when the filter lists none
	kinds        map[nostr.Kind]bool        // nil when the filter lists none
	tags         map[string]map[string]bool // each tag condition's values, by the tag's name
	since, until *int64
}

// conditionsOf reads filter's conditions.
func conditionsOf(filter nostr.Filter) conditions {
	c := conditions{ids: setOf(filter.IDs), authors: setOf(filter.Authors), kinds: setOf(filter.Kinds),
		tags: make(map[string]map[string]bool, len(filter.Tags)), since: filter.Since, until: filter.Until}
	for name, values := range filter.Tags {
		c.tags[name] = setOf(values)
	}
	return c
}

// meet reports whether d meets the conditions, as nostr.Filter.Matches checks an event: its ID, author and kind
// among the filter's, its version made from since to until, and for each tag condition, one of the condition's
// values among d's tags of its name, as tagValues gives them.
func (c conditions) meet(d doc.Doc) bool {
	created := d.Created.Unix()
	if c.ids != nil && !c.ids[d.ID] ||
		c.authors != nil && !c.authors[d.Address.PubKey] ||
		c.kinds != nil && !c.kinds[d.Address.Kind] ||
		c.since != nil && created < *c.since ||
		c.until != nil && created > *c.until {
		return false
	}
	for name, values := range c.tags {
		if !slices.ContainsFunc(tagValues(d, name), func(value string) bool { return values[value] }) {
			return false
		}
	}
	return true
}

// setOf gives values as a set: nil for no list, which is no condition, and an empty set, which holds no value, for an
// empty one.
func setOf[T comparable](values []T) map[T]bool {
	if values == nil {
		return nil
	}
	set := make(map[T]bool, len(values))
	for _, value := range values {
		set[value] = true
	}
	return set
}

// holdsAny reports whether held holds one of wanted.
func holdsAny(held, wanted []string) bool {
	return slices.ContainsFunc(held, func(value string) bool { return slices.Contains(wanted, value) })
}

// tagValues gives d's values of the tags named name that a document keeps: its topics (t), cells (g) and labels in
// the namespace (l); none for any other name.
func tagValues(d doc.Doc, name string) []string {
	switch name {
	case "t":
		return d.Topics
	case "g":
		return d.Cells
	case "l":
		return d.Labels
	}
	return nil
}

// inArea reports whether d has one of area's cells, or there's no area.
func inArea(d doc.Doc, area *query.Area) bool {
	return area == nil || holdsAny(d.Cells, area.Cells)
}

// hasSpecs reports whether, for each of specs, one of d's labels gives what it asks.
func hasSpecs(d doc.Doc, specs []query.Spec) bool {
	for _, spec := range specs {
		if !slices.ContainsFunc(d.Labels, func(text string) bool { return labelOf(text).gives(spec) }) {
			return false
		}
	}
	return true
}

// hasPhrase reports whether one of d's fields holds phrase's keys in a row.
func hasPhrase(d doc.Doc, phrase []string) bool {
	for _, words := range d.Words {
		for at := 0; at+len(phrase) <= len(words); at++ {
			if slices.Equal(words[at:at+len(phrase)], phrase) {
				return true
			}
		}
	}
	return false
}

// lookups gives the word keys q looks up: its words, then its phrases' words, each once.
func lookups(q query.Query) []string {
	words := slices.Clone(q.Words)
	for _, phrase := range q.Phrases {
		for _, word := range phrase {
			if !slices.Contains(words, word) {
				words = append(words, word)
			}
		}
	}
	return words
}
