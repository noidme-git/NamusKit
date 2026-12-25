package index

import (
	"slices"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/search/doc"
	"github.com/noidme-git/NamusKit/relay/search/query"
)

// find gives the documents that meet every condition of q.
func (x *Index) find(q query.Query) []*entry {
	words := lookups(q)
	var found []*entry
	for _, e := range x.narrowest(q, words) {
		if x.matches(e, q, words) {
			found = append(found, e)
		}
	}
	return found
}

// narrowest gives the shortest list that holds every document q can find: the postings of one of its words, the
// documents one of its tag conditions takes, those in its area, those with the value one of its specs names, or
// those priced in its range; or every document held, when it has none of these.
func (x *Index) narrowest(q query.Query, words []string) []*entry {
	shortest := []*entry(x.all)
	consider := func(list []*entry) {
		if len(list) < len(shortest) {
			shortest = list
		}
	}
	for _, word := range words {
		consider(x.words[word])
	}
	for name, values := range q.Filter.Tags {
		consider(x.tagged(name, values))
	}
	if q.Area != nil {
		consider(union(x.cells, q.Area.Cells))
	}
	for _, spec := range q.Specs {
		if spec.Range == nil {
			consider(x.labels[label{name: spec.Name, value: spec.Value, hasValue: true}])
		}
	}
	if q.Price != nil {
		consider(x.pricedIn(*q.Price))
	}
	return shortest
}

// tagged gives the documents with one of values among their tags named name: their topics (t), cells (g) or labels
// in the namespace (l). A document keeps no other tag, so no document has another.
func (x *Index) tagged(name string, values []string) postings {
	switch name {
	case "t":
		return union(x.topics, values)
	case "g":
		return union(x.cells, values)
	case "l":
		labels := make([]label, len(values))
		for index, value := range values {
			labels[index] = labelOf(value)
		}
		return union(x.labels, labels)
	}
	return nil
}

// matches reports whether e meets every condition of q: it isn't hidden, or q includes its status; its fields hold
// each of words, q's lookups, and each of q's phrases in a row in one field; it meets q's filter; it lies in q's
// area, its price in q's range, and its labels give what q's specs ask.
func (x *Index) matches(e *entry, q query.Query, words []string) bool {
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
	return meets(e.doc, q.Filter) && inArea(e.doc, q.Area) && inPrice(e, q.Price) && hasSpecs(e.doc, q.Specs)
}

// inPrice reports whether e's price lies in r, or there's no range.
func inPrice(e *entry, r *query.Range) bool {
	return r == nil || e.priced && within(e.price, *r)
}

// meets reports whether d meets filter's conditions, as nostr.Filter.Matches checks an event: its ID, author and
// kind among the filter's, its version made from Since to Until, and for each tag condition, one of the condition's
// values among d's tags of its name, as tagValues gives them.
func meets(d doc.Doc, filter nostr.Filter) bool {
	created := d.Created.Unix()
	if filter.IDs != nil && !slices.Contains(filter.IDs, d.ID) ||
		filter.Authors != nil && !slices.Contains(filter.Authors, d.Address.PubKey) ||
		filter.Kinds != nil && !slices.Contains(filter.Kinds, d.Address.Kind) ||
		filter.Since != nil && created < *filter.Since ||
		filter.Until != nil && created > *filter.Until {
		return false
	}
	for name, values := range filter.Tags {
		if !holdsAny(tagValues(d, name), values) {
			return false
		}
	}
	return true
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
