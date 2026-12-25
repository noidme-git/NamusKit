package index

import (
	"cmp"
	"container/heap"
	"time"

	"github.com/noidme-git/NamusKit/relay/search/doc"
)

// expiries are the documents held that expire, as a min-heap (container/heap): the one that expires first on top,
// so the index finds those whose time has come without looking at the rest. Each document knows its place in it.
type expiries []*entry

// Len is how many documents the heap holds.
func (h expiries) Len() int {
	return len(h)
}

// Less reports whether the document at i expires before the one at j, or at the same time and was taken first.
func (h expiries) Less(i, j int) bool {
	if order := h[i].doc.Expires.Compare(h[j].doc.Expires); order != 0 {
		return order < 0
	}
	return cmp.Less(h[i].slot, h[j].slot)
}

// Swap swaps the documents at i and j, and their places.
func (h expiries) Swap(i, j int) {
	h[i], h[j] = h[j], h[i]
	h[i].expiring, h[j].expiring = i, j
}

// Push adds a document, an *entry, at the heap's end.
func (h *expiries) Push(item any) {
	e := item.(*entry)
	e.expiring = len(*h)
	*h = append(*h, e)
}

// Pop takes the document at the heap's end.
func (h *expiries) Pop() any {
	last := len(*h) - 1
	e := (*h)[last]
	(*h)[last] = nil
	*h = (*h)[:last]
	e.expiring = notExpiring
	return e
}

// notExpiring is the place among the expiries of a document that isn't among them.
const notExpiring = -1

// expired reports whether d has expired at now (NIP-40): it gives an expiration, and now is at it or after.
func expired(d doc.Doc, now time.Time) bool {
	return !d.Expires.IsZero() && !now.Before(d.Expires)
}

// sweep drops every document held that has expired at now, keeping each one's version as its address's tombstone.
func (x *Index) sweep(now time.Time) {
	for len(x.expiries) > 0 && expired(x.expiries[0].doc, now) {
		x.leave(x.expiries[0])
	}
}

// expire adds e to the expiries, when its document expires.
func (x *Index) expire(e *entry) {
	if !e.doc.Expires.IsZero() {
		heap.Push(&x.expiries, e)
	}
}

// unexpire takes e out of the expiries, when it's among them.
func (x *Index) unexpire(e *entry) {
	if e.expiring != notExpiring {
		heap.Remove(&x.expiries, e.expiring)
	}
}
