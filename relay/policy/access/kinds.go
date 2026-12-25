package access

import (
	"strconv"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
)

// largestKind is the largest kind NIP-01 has: kinds run from 0 to 65,535.
const largestKind nostr.Kind = 65535

// checkKinds refuses kinds, a list of kinds at path under a rule's options, when it names none (NoKinds), and each
// kind outside NIP-01's 0 to 65,535 at its place in the list (nostr.OutOfRange). No event has such a kind, so a
// mistyped kind is refused rather than left to match nothing, which would leave its kind's events unchecked.
func checkKinds(o *profile.Options, path string, kinds []nostr.Kind) {
	if len(kinds) == 0 {
		o.Refuse(path, NoKinds)
	}
	for index, kind := range kinds {
		if kind < 0 || kind > largestKind {
			o.Refuse(path+"["+strconv.Itoa(index)+"]", nostr.OutOfRange)
		}
	}
}
