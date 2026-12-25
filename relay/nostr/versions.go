package nostr

// Replaces reports whether e replaces the version of its address made at createdAt with the ID id, as NIP-01 orders
// the versions of a replaceable or addressable event: e was made later, or in the same second with the lower ID. No
// ID is lower than the empty one, so an empty id stands for an address that nothing made in its second replaces, as
// a deletion (NIP-09) made then removes every version made up to it.
func (e Event) Replaces(createdAt int64, id string) bool {
	return e.CreatedAt > createdAt || e.CreatedAt == createdAt && e.ID < id
}
