// Package policytest is test support for write-policy rules and the chains that run them: the inputs a relay gives a
// rule, made from events signed by keys that short seeds work out (package nostrtest), so a test names its people
// ("alice", "bob"); and a fake of the facts a relay keeps, which knows what a test tells it and records what a chain
// or a rule writes. Only tests and other test support import it, which the layout tests check.
//
// Level: molecule.
// Test support.
package policytest

import (
	"context"
	"slices"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/policy"
)

// Sender is one person who sends a relay events: the key a seed works out, and the source the events come from.
// Two senders on one home network share a Source.
type Sender struct {
	// Signer signs the sender's events.
	Signer nostrtest.Signer
	// Source is how the sender's events come, and from which network.
	Source policy.Source
}

// NewSender makes the sender whose key seed works out (nostrtest.NewSigner): a client over IPv4, on a network of its
// own, named "network:" and the seed, in place of the keyed hash a relay names it by.
func NewSender(seed string) Sender {
	return Sender{
		Signer: nostrtest.NewSigner(seed),
		Source: policy.Source{Type: policy.SourceIPv4, Network: "network:" + seed},
	}
}

// Input is event as a rule reads it when the sender sends it, and the relay receives it and decides at now: signed by
// the sender's key, with the JSON a relay sends as its Raw, from the sender's source. The same event and time give
// the same input. A test that needs the event received before it's decided sets Received.
func (s Sender) Input(event nostr.Event, now time.Time) policy.Input {
	signed, err := s.Signer.Sign(context.Background(), event)
	if err != nil {
		panic("policytest: a seed's signer signs every event: " + err.Error())
	}
	raw, _ := signed.MarshalJSON() // it writes into memory: nothing to fail
	return policy.Input{Event: signed, Raw: raw, Source: s.Source, Received: now, Now: now}
}

// Facts is a fake of the facts a relay keeps (policy.Facts and policy.FactsWriter), in memory. It knows what a test
// tells it, through its fields or through the writes a chain makes, and keeps every write, so a test reads both back.
// It does what those interfaces say a relay's store does:
//
//   - Accept and Hold record the event's author as first seen at the input's Now, unless it was seen before;
//   - Hold keeps the event with its reasons, unless it holds it already, and Held gives back the first reason; of the
//     versions of an address awaiting a decision, it keeps the newest alone, as NIP-01 orders them; a held event
//     lapses at its expiry (NIP-40), at the time Now gives, and a lapsed version keeps out no other;
//   - Accept ends the hold of each version of its event's address awaiting a decision older than the event;
//   - a held event a test marks approved (Held.Approved) is held no more: Held answers false for it, and Approved
//     reports it until it lapses; it waits for its import, kept beside a newer version of its address and keeping out
//     an older one, until Accept takes it, which drops it;
//   - SetAddress replaces what is kept of an address, and Live counts a key's addresses in a category that no
//     deletion, sale or takedown freed and that haven't lapsed at the time Now gives, an address lapsing at its
//     Expires;
//   - SetTally replaces what is kept of a tally, and Tally gives it back, lapsed or not, as a relay may;
//   - HeldAt reports an address of which Holds keeps a version that Held gives a reason for, or Approved reports.
//
// Its zero value knows nothing: no key seen, no address, no hold, no tally, and an empty ban list. Use a *Facts,
// from one goroutine at a time, as a relay's plugin does.
type Facts struct {
	// Now is the store's clock, which Live, Held and Hold read; nil for one that shows the zero Time, at which nothing
	// has lapsed.
	Now func() time.Time
	// Seen are when the relay first took an event by each key.
	Seen map[string]time.Time
	// Addresses are what the relay keeps of each address.
	Addresses map[nostr.Address]policy.AddressFacts
	// Holds are the events the relay holds for review, by their IDs.
	Holds map[string]Held
	// BanList is the ban list in force; nil for an empty one.
	BanList *bans.List
	// Accepted are the events the relay accepted, in order.
	Accepted []policy.Input
	// Tallies are the tallies rules keep, by their names.
	Tallies map[string]policy.Tally
}

// Held is an event a Facts holds for review: as it came, every hold's reason, in the chain's order, and whether a
// moderator approved it.
type Held struct {
	// Input is the event as it came, its exact bytes in Raw.
	Input policy.Input
	// Reasons are every hold's reason; the first is the answer its sender got.
	Reasons []nostr.Reason
	// Approved reports that a moderator approved it, as a test marks it: Held answers false for it, and Approved true
	// until it lapses, and it waits for its import, beside a newer version of its address, until Accept takes it, as
	// the relay imports it.
	Approved bool
}

// FirstSeen is when the relay first took an event by key, accepting it or holding it; false when it never has.
func (f *Facts) FirstSeen(key string) (time.Time, bool) {
	at, seen := f.Seen[key]
	return at, seen
}

// Live counts key's addresses that hold a slot in category, which isn't empty, and that are neither freed nor lapsed
// at the time Now gives.
func (f *Facts) Live(key, category string) int {
	now := f.now()
	live := 0
	for address, facts := range f.Addresses {
		lapsed := !facts.Expires.IsZero() && !now.Before(facts.Expires)
		if address.PubKey == key && category != "" && facts.Category == category && !facts.Freed && !lapsed {
			live++
		}
	}
	return live
}

// Address is what the relay keeps of a; false when it keeps nothing.
func (f *Facts) Address(a nostr.Address) (policy.AddressFacts, bool) {
	facts, kept := f.Addresses[a]
	return facts, kept
}

// Held is the first reason of the event the relay holds by id; false when it holds none, or the one it holds is
// approved, or has lapsed at the time Now gives.
func (f *Facts) Held(id string) (nostr.Reason, bool) {
	held, found := f.Holds[id]
	if !found || held.Approved || len(held.Reasons) == 0 || f.lapsed(held.Input.Event) {
		return nostr.Reason{}, false
	}
	return held.Reasons[0], true
}

// Approved reports whether the relay keeps an event by id that a moderator approved, which Accept hasn't taken yet,
// and which hasn't lapsed at the time Now gives.
func (f *Facts) Approved(id string) bool {
	held, found := f.Holds[id]
	return found && held.Approved && !f.lapsed(held.Input.Event)
}

// HeldAt reports whether Holds keeps a version of a that Held gives a reason for, or that Approved reports.
func (f *Facts) HeldAt(a nostr.Address) bool {
	for id, held := range f.Holds {
		if at, has := held.Input.Event.Address(); has && at == a {
			if _, isHeld := f.Held(id); isHeld || f.Approved(id) {
				return true
			}
		}
	}
	return false
}

// Bans is BanList, or an empty list when it's nil.
func (f *Facts) Bans() *bans.List {
	if f.BanList == nil {
		return bans.Parse(nil)
	}
	return f.BanList
}

// Accept records in as accepted, and its author as first seen at in.Now unless it was seen before. It holds no
// version of in's address awaiting a decision older than in, as NIP-01 orders them: the relay serves in. An approved
// version waits for its import, which drops it.
func (f *Facts) Accept(in policy.Input) {
	f.Accepted = append(f.Accepted, in)
	f.see(in)
	if held, found := f.Holds[in.Event.ID]; found && held.Approved {
		delete(f.Holds, in.Event.ID) // a moderator approved it, and the relay takes it now
	}
	if address, has := in.Event.Address(); has {
		for id, held := range f.Holds {
			if other, hasOther := held.Input.Event.Address(); hasOther && other == address && !held.Approved &&
				isNewer(in.Event, held.Input.Event) {
				delete(f.Holds, id)
			}
		}
	}
}

// Hold keeps in with reasons, unless it holds an event by its ID already, and records its author as first seen at
// in.Now unless it was seen before. Of the versions of an address awaiting a decision, it keeps the newest alone: a
// newer version replaces the one it holds, and an older one isn't kept, unless the one it holds has lapsed at the time
// Now gives. An approved version is kept beside a newer one until its import, and keeps out an older one.
func (f *Facts) Hold(in policy.Input, reasons []nostr.Reason) {
	f.see(in)
	if _, found := f.Holds[in.Event.ID]; found {
		return
	}
	if address, has := in.Event.Address(); has {
		var replaced []string
		for id, held := range f.Holds {
			other, hasOther := held.Input.Event.Address()
			switch {
			case !hasOther || other != address:
			case !isNewer(in.Event, held.Input.Event) && !f.lapsed(held.Input.Event):
				return
			case !held.Approved:
				replaced = append(replaced, id)
			}
		}
		for _, id := range replaced {
			delete(f.Holds, id)
		}
	}
	if f.Holds == nil {
		f.Holds = map[string]Held{}
	}
	f.Holds[in.Event.ID] = Held{Input: in, Reasons: slices.Clone(reasons)}
}

// isNewer reports whether event is a newer version of its address than other, as NIP-01 orders versions: made later,
// or in the same second with the lower ID.
func isNewer(event, other nostr.Event) bool {
	return event.CreatedAt > other.CreatedAt || event.CreatedAt == other.CreatedAt && event.ID < other.ID
}

// lapsed reports whether event has lapsed at the time Now gives, at its expiry (NIP-40). An expiration tag that
// doesn't read gives none.
func (f *Facts) lapsed(event nostr.Event) bool {
	seconds, has, _ := event.Expiration()
	return has && !f.now().Before(time.Unix(seconds, 0))
}

// now is the time Now gives, or the zero Time when Now is nil.
func (f *Facts) now() time.Time {
	if f.Now == nil {
		return time.Time{}
	}
	return f.Now()
}

// SetAddress records facts for a, in place of what was kept.
func (f *Facts) SetAddress(a nostr.Address, facts policy.AddressFacts) {
	if f.Addresses == nil {
		f.Addresses = map[nostr.Address]policy.AddressFacts{}
	}
	f.Addresses[a] = facts
}

// see records in's author as first seen at in.Now, unless it was seen before.
func (f *Facts) see(in policy.Input) {
	if _, seen := f.Seen[in.Event.PubKey]; seen {
		return
	}
	if f.Seen == nil {
		f.Seen = map[string]time.Time{}
	}
	f.Seen[in.Event.PubKey] = in.Now
}

// Tally is the tally kept by name; the zero Tally when there's none.
func (f *Facts) Tally(name string) policy.Tally {
	return f.Tallies[name]
}

// SetTally records t by name, in place of what was kept.
func (f *Facts) SetTally(name string, t policy.Tally) {
	if f.Tallies == nil {
		f.Tallies = map[string]policy.Tally{}
	}
	f.Tallies[name] = t
}
