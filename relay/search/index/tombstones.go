package index

import (
	"container/list"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

// tombstone is one thing an index remembers of a document it doesn't hold, so the document isn't taken again: an
// address that holds no document, whose newest version the tombstones keep, or a key's request to delete an event the
// index doesn't hold. One of its two fields is set, and the other is zero.
type tombstone struct {
	address  nostr.Address
	deletion authored
}

// tombstones are an index's tombstones, no more than its limit: past it, they forget the oldest first, the one made
// or renewed longest ago. They own every version the index keeps of an address that holds no document, and every
// request it keeps to delete an event it doesn't hold.
type tombstones struct {
	limit    int
	order    list.List                   // every tombstone, the oldest first
	places   map[tombstone]*list.Element // each tombstone's place in order
	versions map[nostr.Address]version   // the version each address's tombstone keeps
}

// newTombstones gives no tombstones, to keep no more than limit.
func newTombstones(limit int) tombstones {
	return tombstones{limit: limit, places: map[tombstone]*list.Element{}, versions: map[nostr.Address]version{}}
}

// version gives the version address's tombstone keeps, if it has one.
func (s *tombstones) version(address nostr.Address) (version, bool) {
	v, isKept := s.versions[address]
	return v, isKept
}

// isDeleted reports whether request, a key's request to delete an event, is kept.
func (s *tombstones) isDeleted(request authored) bool {
	_, isKept := s.places[tombstone{deletion: request}]
	return isKept
}

// keepVersion keeps v as the version of address, which holds no document, as the newest tombstone.
func (s *tombstones) keepVersion(address nostr.Address, v version) {
	s.versions[address] = v
	s.mark(tombstone{address: address})
}

// keepDeletion keeps request, a key's request to delete an event, as the newest tombstone.
func (s *tombstones) keepDeletion(request authored) {
	s.mark(tombstone{deletion: request})
}

// clear takes address's tombstone out, if it has one: the address holds a document now, which carries its version.
func (s *tombstones) clear(address nostr.Address) {
	s.takeOut(tombstone{address: address})
}

// clearDeletion takes request, a key's request to delete an event, out, if it's kept: the event came, and its
// version keeps it out now.
func (s *tombstones) clearDeletion(request authored) {
	s.takeOut(tombstone{deletion: request})
}

// takeOut takes t out, if it's kept.
func (s *tombstones) takeOut(t tombstone) {
	if place, isKept := s.places[t]; isKept {
		s.forget(place)
	}
}

// mark makes t the newest tombstone, whether it's new or renewed, and forgets the oldest past the limit.
func (s *tombstones) mark(t tombstone) {
	if place, isKept := s.places[t]; isKept {
		s.order.MoveToBack(place)
	} else {
		s.places[t] = s.order.PushBack(t)
	}
	for s.order.Len() > s.limit {
		s.forget(s.order.Front())
	}
}

// forget takes out the tombstone at place, and the version it keeps.
func (s *tombstones) forget(place *list.Element) {
	t := s.order.Remove(place).(tombstone)
	delete(s.places, t)
	if t.deletion == (authored{}) {
		delete(s.versions, t.address)
	}
}
