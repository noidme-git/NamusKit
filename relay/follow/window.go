package follow

// window remembers the IDs of the last events a follower handed on, up to a count, so an event that comes again
// while its ID is remembered is dropped. When it's full, it forgets the ID it remembered first.
//
// Bound: size, the ID remembered first forgotten first, as TestTheWindowDropsDuplicatesAndHoldsItsCount shows.
type window struct {
	size int
	ids  map[string]struct{}
	ring []string // the IDs remembered, in the order they came, from next once the ring is full
	next int      // where the next ID goes, once the ring is full
}

// newWindow makes a window that remembers size IDs. It grows to its size as IDs come.
func newWindow(size int) *window {
	return &window{size: size, ids: map[string]struct{}{}}
}

// holds reports whether the window remembers id.
func (w *window) holds(id string) bool {
	_, held := w.ids[id]
	return held
}

// remember adds id to the window, forgetting the ID remembered first when it's full.
func (w *window) remember(id string) {
	if w.holds(id) {
		return
	}
	if len(w.ring) < w.size {
		w.ring = append(w.ring, id)
	} else {
		delete(w.ids, w.ring[w.next])
		w.ring[w.next] = id
		w.next = (w.next + 1) % len(w.ring)
	}
	w.ids[id] = struct{}{}
}
