package shape

import "github.com/noidme-git/NamusKit/relay/policy/profile"

// Register adds the package's rules to r, by the names a profile gives them: "kinds", "dates", "size", "tags" and
// "expiry". A rule's options are its Options type's fields, by their JSON names, such as KindsOptions. A program calls
// it once, as it starts, before it builds a profile.
func Register(r *profile.Registry) {
	r.Add("kinds", newKinds)
	r.Add("dates", newDates)
	r.Add("size", newSize)
	r.Add("tags", newTags)
	r.Add("expiry", newExpiry)
	r.Add("deletion", newDeletion)
}
