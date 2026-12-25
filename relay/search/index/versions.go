package index

import (
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/search/doc"
)

// version is one version of an address (NIP-01): when it was made, in seconds, and its event's ID. A version with no
// ID stands for the end of every version made up to its second, as a deletion of the address asks (NIP-09): nothing
// made in its second replaces it.
type version struct {
	created int64
	id      string
}

// versionOf is d's version.
func versionOf(d doc.Doc) version {
	return version{created: d.Created.Unix(), id: d.ID}
}

// replaces reports whether v replaces w, as NIP-01 orders an address's versions (nostr.Event.Replaces): v was made
// later, or in the same second with the lower ID.
func (v version) replaces(w version) bool {
	return nostr.Event{ID: v.id, CreatedAt: v.created}.Replaces(w.created, w.id)
}
