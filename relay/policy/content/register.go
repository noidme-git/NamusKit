package content

import (
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
)

// Register adds the package's rule to r, by the name a profile gives it: "content". The rule hands each ticket draft
// a flag opens to open, once its chain has accepted the event, from the goroutine its chain runs on: such as the
// program's writer to the moderation worker's spool. A program that takes no drafts gives nil, and a profile whose
// rule flags then doesn't build, its flags refused at their actions (NoDrafts). A program calls it as it makes the
// Registry it builds a profile with.
//
// Its constructor reads the rule's options (Options) strictly, and refuses, each at its path under them, every fault
// it finds at once: what strict refuses, what this package's problems name, a reference to no list file
// (profile.UnknownReference), words that aren't one line a client reads (profile.BadWords), an exemption with a value
// that isn't a key (access.BadKey), and a screen's document that package detect refuses, with its problem and where
// in the document it is.
func Register(r *profile.Registry, open func(contract.TicketDraft)) {
	r.Add("content", func(o *profile.Options) policy.Rule {
		return newRule(o, open)
	})
}
