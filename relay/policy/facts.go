package policy

import (
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// Facts are what the relay keeps about the events it decided before, which rules read. A relay keeps them in one
// store, on its own clock, so its answers about what is live or has lapsed are as of that clock's now. Keys are
// public keys as 64 lowercase hex digits, and IDs are events' IDs, the same.
//
// A relay keeps its facts within a bound, so it may forget some, but only those whose loss makes no rule's answer
// looser: a key it first saw, an address that holds no slot, and a tally that has lapsed or never lapses, as each
// method says.
type Facts interface {
	// FirstSeen is when the relay first took an event by key, accepting it or holding it for review; false when it
	// never has, or has forgotten it, as a relay may: a key it forgot looks new, as a key it never saw does, which a
	// rule treats as strictly as a key it knows, or more so.
	FirstSeen(key string) (time.Time, bool)
	// Live counts key's addresses that hold a slot in category: those whose newest version hasn't lapsed and that
	// no deletion, sale or takedown has freed.
	Live(key, category string) int
	// Tally is the tally a rule keeps by name, such as a key's new items today; the zero Tally when it keeps none, as
	// once it forgot it (FactsWriter.SetTally).
	Tally(name string) Tally
	// Address is what the relay keeps of an address; false when it keeps nothing, as once it forgot an address that
	// holds no slot, as a relay may: one a deletion, a sale or a takedown freed, one that has lapsed, or one in no
	// category. A version at an address it forgot starts a new item, as one at a new address does.
	Address(a nostr.Address) (AddressFacts, bool)
	// Held is the reason the relay answered an event it holds for review with, by the event's ID, so a resent held
	// event gets the same answer; false when it doesn't hold it, as once a newer version of its address replaced it,
	// or once it lapsed at its expiry (NIP-40).
	Held(id string) (nostr.Reason, bool)
	// Approved reports whether a moderator approved the event the relay held for review by id, which the relay hasn't
	// accepted since; false once it lapsed at its expiry (NIP-40), as the relay would serve it no more. The relay holds
	// it no more: Held answers false for it, and its chain lets it pass every hold, as it's imported byte for byte.
	Approved(id string) bool
	// HeldAt reports whether the relay holds a version of the address a for review, awaiting a moderator's decision
	// or, once approved, its import, as Held and Approved report it by its ID.
	HeldAt(a nostr.Address) bool
	// Bans is the ban list in force, never nil.
	Bans() *bans.List
}

// FactsWriter records facts, for the chain and the rules that commit.
type FactsWriter interface {
	Facts
	// Accept records an event the chain accepted. The chain calls it before its committers, so the store learns
	// whatever every accepted event teaches it, such as its author's FirstSeen, whichever rules a profile lists. It
	// holds no version of the event's address awaiting a decision older than the event, as NIP-01 orders them, since
	// the relay serves the newer one; a version a moderator approved waits for its import.
	Accept(in Input)
	// Hold keeps an event the chain holds for review: its exact bytes (in.Raw), and every hold's reason, in the
	// chain's order. The first is the answer its sender got, which Held gives back. Of the versions of an address
	// awaiting a decision, it keeps the newest alone, as NIP-01 orders them: made later, or in the same second with
	// the lower ID. A version a moderator approved is held no more, but kept beside a newer one until its import, and
	// it keeps out an older one. A held event lapses at its expiry (NIP-40), on the store's clock, and a lapsed version
	// keeps out no other.
	Hold(in Input, reasons []nostr.Reason)
	// SetAddress records what the relay keeps of an address, in place of what it kept. A committer calls it as its
	// chain accepts a version of an address, or an event that frees one's slot.
	SetAddress(a nostr.Address, facts AddressFacts)
	// SetTally records a tally by name, in place of what was kept. A committer calls it as its chain accepts or holds
	// an event the tally counts. A rule names its tallies starting with its ID and a colon, so no two rules' tallies
	// meet. A relay may forget a tally once it has lapsed, and one that never lapses (the zero Lapses) once it keeps
	// more facts than its bound, but never one that will lapse: so a rule keeps a tally that never lapses only where
	// forgetting it makes the rule stricter, as a mark that a key is new no more, and counts what a loss would loosen
	// in a tally that lapses.
	SetTally(name string, t Tally)
}

// AddressFacts are what the relay keeps of one address, whichever of its versions is newest, for the rules that
// count addresses, such as a quota. The zero AddressFacts holds no slot in a category, and doesn't lapse.
type AddressFacts struct {
	// Category is the category its newest version takes a slot in; empty for none, as a sold item's takes none.
	Category string
	// Published is when its first version said it was published, which its later versions keep.
	Published time.Time
	// Expires is when its newest version lapses, freeing its slot; the zero Time for never.
	Expires time.Time
	// Freed reports that a deletion or a moderator's takedown freed its slot, and no newer version took it again.
	Freed bool
	// Made is when its newest version was made, as that version's created_at gives it; or, once a deletion freed it,
	// when the deletion was made. A version that doesn't replace the one Made and ID name (nostr.Event.Replaces) is
	// one a relay drops (NIP-01, NIP-09).
	Made time.Time
	// ID is its newest version's ID, which breaks a tie between versions made in one second: the lower ID wins
	// (NIP-01). It's empty once a deletion freed the address, so no version made in the deletion's second wins.
	ID string
	// Renewals counts the versions that put its expiry later, since the first version after it was freed, or ever.
	Renewals int
}

// Tally is a count a rule keeps through the facts, such as a key's new items in a day, which starts again from
// nothing as it lapses.
type Tally struct {
	// N is how many it has counted.
	N int
	// Lapses is when it starts again from nothing; the zero Time for never.
	Lapses time.Time
}

// Count is the tally's count at now: N before it lapses, and nothing at Lapses or after.
func (t Tally) Count(now time.Time) int {
	if !t.Lapses.IsZero() && !now.Before(t.Lapses) {
		return 0
	}
	return t.N
}
