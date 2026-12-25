package shape

import "github.com/noidme-git/NamusKit/relay/policy/profile"

// Register adds the package's six rules to r, by the names a profile gives them: "kinds", "dates", "size", "tags",
// "expiry" and "deletion". A rule's options are its Options type's fields, by their JSON names, such as KindsOptions,
// read strictly: a misspelt option, or one in another case, is refused at its path, at any depth. A program calls it
// once, as it starts, before it builds a profile.
func Register(r *profile.Registry) {
	r.Add("kinds", newKinds)
	r.Add("dates", newDates)
	r.Add("size", newSize)
	r.Add("tags", newTags)
	r.Add("expiry", newExpiry)
	r.Add("deletion", newDeletion)
}
