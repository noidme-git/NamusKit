package index

import (
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/search/doc"
)

// deletionKind is the kind of a request to delete events (NIP-09).
const deletionKind nostr.Kind = 5

// authored is an event's ID and a key: the key's request to delete the event, which ends it only when the event is
// the key's own.
type authored struct {
	id, key string
}

// Delete applies request, a request to delete events (NIP-09, kind 5): it drops what the request names that its
// author made, and keeps it out. An e tag names an event by its ID: its document goes, now or whenever it comes. An a
// tag names an address: every version of it made up to the request's created_at goes, now or whenever it comes, and
// a version made later is taken. A request names another key's events to no effect, as NIP-09 says, and a value that
// names no event or address names nothing. It refuses an event of another kind with ErrNotDeletion.
func (x *Index) Delete(request nostr.Event) error {
	if request.Kind != deletionKind {
		return ErrNotDeletion
	}
	x.lock.Lock()
	defer x.lock.Unlock()
	x.sweep(x.now())
	for _, eventID := range request.TagValues("e") {
		if !nostr.IsEventID(eventID) {
			continue
		}
		// An event the index doesn't hold may come later, so the request is kept until it does. One it holds goes
		// now when the request's author made it, and leave keeps its version, which keeps it out from then on; one
		// another key made, the request never deletes, as an event's ID fixes its author. Neither keeps the request.
		switch e := x.byID[eventID]; {
		case e == nil:
			x.tombstones.keepDeletion(authored{id: eventID, key: request.PubKey})
		case e.doc.Address.PubKey == request.PubKey:
			x.leave(e)
		}
	}
	for _, text := range request.TagValues("a") {
		if address, err := nostr.ParseAddress(text); err == nil && address.PubKey == request.PubKey {
			x.end(address, version{created: request.CreatedAt})
		}
	}
	return nil
}

// end ends every version at address made up to upTo, a version with no ID, which the address's tombstone keeps: the
// document held there goes when it's no newer, and so does any such version that comes later.
func (x *Index) end(address nostr.Address, upTo version) {
	if seen, isSeen := x.seen(address); isSeen && !upTo.replaces(seen) {
		return
	}
	if e := x.held[address]; e != nil {
		x.drop(e)
	}
	x.tombstones.keepVersion(address, upTo)
}

// isDeleted reports whether d's author asked to delete its event, and the request is kept.
func (x *Index) isDeleted(d doc.Doc) bool {
	return x.tombstones.isDeleted(authored{id: d.ID, key: d.Address.PubKey})
}
