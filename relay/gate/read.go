package gate

import (
	"slices"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

// ReadRule says who may read the events of some kinds.
type ReadRule struct {
	// Kinds are the kinds the rule decides; nil for every kind.
	Kinds []nostr.Kind `json:"kinds"`
	// Who may read them. A value Who doesn't name refuses, as NoOne does.
	Who Who `json:"who"`
}

// ReadPolicy decides which filters a connection may read with: a REQ's, a COUNT's (NIP-45) or a NEG-OPEN's (NIP-77).
type ReadPolicy struct {
	// Rules decide in their order: a kind's rule is the first that names it, or names no kinds. A kind no rule
	// decides is read by no one.
	Rules []ReadRule
	// Moderators are the keys AnyModerator lets read, and ServeFilter sends events held for review, each a public key
	// as 64 lowercase hex digits.
	Moderators []string
}

// Check finds the refusal of filters the policy gives s, or none. A filter meets the rule of each kind it can match:
// each kind it names, or every kind when it names none. So does a filter with an empty list of kinds, which NIP-01
// reads as no kind, since a relay behind the gate may read it as every kind.
//
// A read no login can serve comes first, so a connection is never asked to log in for it: when one of filters can
// match a kind no rule decides, or one whose rule serves no one (NoOne, or a who reads don't take), the refusal is
// ReadNotServed. Otherwise the rules each filter meets are checked in their order, filter by filter, and the first
// that refuses gives the refusal.
//
// Filters are as package nostr's ParseFilter reads them. A recipient (#p) in a form other than 64 lowercase hex
// digits is refused as a key the connection didn't log in as, since a relay that reads hex in any case would read it
// as the key it spells.
func (p ReadPolicy) Check(s Session, filters ...nostr.Filter) (Refusal, bool) {
	met := make([][]int, len(filters))
	for place, filter := range filters {
		indexes, undecided := deciding(p.Rules, filter.Kinds)
		if undecided || slices.ContainsFunc(indexes, p.servesNoOne) {
			return ReadNotServed, true
		}
		met[place] = indexes
	}
	for place, filter := range filters {
		for _, index := range met[place] {
			if refusal, refused := p.refusal(p.Rules[index].Who, s, filter); refused {
				return refusal, true
			}
		}
	}
	return "", false
}

// servesNoOne reports whether the rule at index serves no connection: its who is NoOne, or one reads don't take.
func (p ReadPolicy) servesNoOne(index int) bool {
	switch p.Rules[index].Who {
	case Anyone, AnyLogin, Recipient, AnyModerator:
		return false
	}
	return true
}

// refusal is why who, in the policy, refuses filter to s, if it does. Check refuses a who that serves no one before
// it asks.
func (p ReadPolicy) refusal(who Who, s Session, filter nostr.Filter) (Refusal, bool) {
	switch who {
	case Anyone:
		return "", false
	case AnyLogin:
		if !s.hasLogin() {
			return ReadNeedsLogin, true
		}
		return "", false
	case Recipient:
		if !s.hasLogin() {
			return ReadNeedsLogin, true
		}
		recipients := filter.Tags["p"]
		if len(recipients) == 0 {
			return ReadNeedsRecipient, true
		}
		for _, key := range recipients {
			if !nostr.IsPublicKey(key) || !s.loggedInAs(key) && s.claimed(key) {
				return ReadNeedsRecipientLogin, true
			}
		}
		return "", false
	case AnyModerator:
		if !s.hasLogin() {
			return ReadNeedsLogin, true
		}
		if !p.moderates(s) {
			return ReadNeedsModerator, true
		}
		return "", false
	}
	return ReadNotServed, true
}

// moderates reports whether s logged in as one of the policy's moderators.
func (p ReadPolicy) moderates(s Session) bool {
	return s.loggedInAsAny(p.Moderators)
}

// decidedKinds are the kinds the rule decides; nil for every kind.
func (r ReadRule) decidedKinds() []nostr.Kind {
	return r.Kinds
}
