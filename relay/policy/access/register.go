package access

import "github.com/noidme-git/NamusKit/relay/policy/profile"

// Register adds the package's rules to r, by the names a profile gives them: "pow", "authors", "bans" and "rate".
// A program calls it once, as it starts, before it builds a profile.
func Register(r *profile.Registry) {
	r.Add("pow", newPow)
	r.Add("authors", newAuthors)
	r.Add("bans", newBans)
	r.Add("rate", newRate)
}
