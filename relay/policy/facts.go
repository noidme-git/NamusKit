package policy

import (
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// Facts are what the relay keeps about the events it decided before, which rules read. A relay keeps them in one
// store, on its own clock, so its answers about what is live or has lapsed are as of that clock's now. Keys are
// public keys as 64 lowercase hex digits, and IDs are events' IDs, the same.
type Facts interface {
	// FirstSeen is when the relay first took an event by key, accepting it or holding it for review; false when it
	// never has.
	FirstSeen(key string) (time.Time, bool)
	// Live counts key's addresses that hold a slot in category: those whose newest version hasn't lapsed and that
	// no deletion, sale or takedown has freed.
	Live(key, category string) int
	// Address is what the relay keeps of an address; false when it keeps nothing.
	Address(a nostr.Address) (AddressFacts, bool)
	// Held is the reason the relay answered an event it holds for review with, by the event's ID, so a resent held
	// event gets the same answer; false when it doesn't hold it, as once a newer version of its address replaced it,
	// or once it lapsed at its expiry (NIP-40).
	Held(id string) (nostr.Reason, bool)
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
}

// AddressFacts are what the relay keeps of one address, whichever of its versions is newest, for the rules that
// count addresses, such as a quota. The zero AddressFacts holds no slot in a category, and doesn't lapse.
type AddressFacts struct {
	// Category is the category the address holds a slot in; empty for none.
	Category string
	// Published is when its first version said it was published, which its later versions keep.
	Published time.Time
	// Expires is when its newest version lapses, freeing its slot; the zero Time for never.
	Expires time.Time
	// Freed reports that a deletion, a sale or a takedown freed its slot.
	Freed bool
}
