package access

import (
	"strconv"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
)

// checkKinds refuses kinds, a list of kinds at path under a rule's options, when it names none (NoKinds), and each
// kind outside NIP-01's 0 to 65,535 at its place in the list (nostr.OutOfRange). No event has such a kind, so a
// mistyped kind is refused rather than left to match nothing, which would leave its kind's events unchecked.
func checkKinds(o *profile.Options, path string, kinds []nostr.Kind) {
	if len(kinds) == 0 {
		o.Refuse(path, NoKinds)
	}
	for index, kind := range kinds {
		if !kind.IsValid() {
			o.Refuse(path+"["+strconv.Itoa(index)+"]", nostr.OutOfRange)
		}
	}
}
