package index

// IDs gives the IDs of the events of the documents the index holds, in the order it took them, once it has dropped
// those that have expired: what a program checks against its relay, to find those the relay no longer holds, which
// Forget drops.
func (x *Index) IDs() []string {
	x.lock.Lock()
	defer x.lock.Unlock()
	x.sweep(x.now())
	ids := make([]string, len(x.all))
	for at, e := range x.all {
		ids[at] = e.doc.ID
	}
	return ids
}

// Forget drops the documents of the events ids name, as their relay no longer holds them: deleted on its own machine,
// or pruned, which no event tells a follower of. It keeps nothing of them, no tombstone, as the index mirrors its
// relay: an event given again, as an import brings one back to its relay, is taken, whatever its version. An ID the
// index holds no document of changes nothing. It gives how many documents it dropped.
func (x *Index) Forget(ids ...string) int {
	x.lock.Lock()
	defer x.lock.Unlock()
	x.sweep(x.now())
	dropped := 0
	for _, eventID := range ids {
		if e := x.byID[eventID]; e != nil {
			x.drop(e)
			dropped++
		}
	}
	return dropped
}
