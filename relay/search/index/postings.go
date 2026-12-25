package index

import (
	"cmp"
	"slices"
)

// postings are documents in the order the index took them, by slot: the list it keeps for each word key, and for
// every document it holds.
type postings []*entry

// with gives p with e added. The index takes e after every document in p, so e goes last.
func (p postings) with(e *entry) postings {
	return append(p, e)
}

// without gives p without e.
func (p postings) without(e *entry) postings {
	if at, found := p.find(e); found {
		return slices.Delete(p, at, at+1)
	}
	return p
}

// holds reports whether p holds e.
func (p postings) holds(e *entry) bool {
	_, found := p.find(e)
	return found
}

// find gives where e is in p, or where it would be, and whether it's there.
func (p postings) find(e *entry) (int, bool) {
	return slices.BinarySearchFunc(p, e.slot, func(held *entry, slot int) int {
		return cmp.Compare(held.slot, slot)
	})
}

// takeOut takes e out of the list lists keeps under key, and the key out when its list is left empty.
func takeOut[K comparable](lists map[K]postings, key K, e *entry) {
	if list := lists[key].without(e); len(list) > 0 {
		lists[key] = list
	} else {
		delete(lists, key)
	}
}
