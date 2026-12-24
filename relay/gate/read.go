package gate

import "github.com/noidme-git/NamusKit/relay/nostr"

// Who is who may read or write a class of events, as a rule names it.
type Who string

// Who reads.
const (
	// Anyone is every connection, logged in or not.
	Anyone Who = "anyone"
	// AnyLogin is a connection logged in as any key.
	AnyLogin Who = "login"
	// Recipient is a logged-in connection whose filter names the events' recipients (#p), each a key it logged in as
	// or one that has never logged in to the relay: a group's tag or a mailbox, which has no private key to log in
	// with.
	Recipient Who = "recipient"
	// AnyModerator is a connection logged in as one of the policy's moderators.
	AnyModerator Who = "moderators"
	// NoOne is no connection.
	NoOne Who = "none"
)

// ReadRule says who may read the events of some kinds.
type ReadRule struct {
	// Kinds are the kinds the rule decides; nil for every kind.
	Kinds []nostr.Kind
	// Who may read them. A value Who doesn't name refuses, as NoOne does.
	Who Who
}

// ReadPolicy decides which filters a connection may read with: a REQ's, a COUNT's (NIP-45) or a NEG-OPEN's (NIP-77).
type ReadPolicy struct {
	// Rules decide in their order: a kind's rule is the first that names it, or names no kinds. A kind no rule
	// decides is read by no one.
	Rules []ReadRule
	// Moderators are the keys AnyModerator lets read, each a public key as 64 lowercase hex digits.
	Moderators []string
}

// Check finds the refusal of the first of filters the policy refuses to s, or none. A filter meets the rule of each
// kind it can match: each kind it names, or every kind when it names none. So does a filter with an empty list of
// kinds, which NIP-01 reads as no kind, since a relay behind the gate may read it as every kind. The rules it meets
// are checked in their order, and the first that refuses gives the refusal; a kind no rule decides comes last.
//
// Filters are as package nostr's ParseFilter reads them. A recipient (#p) in a form other than 64 lowercase hex
// digits is refused as a key the connection didn't log in as, since a relay that reads hex in any case would read it
// as the key it spells.
func (p ReadPolicy) Check(s Session, filters ...nostr.Filter) (Refusal, bool) {
	for _, filter := range filters {
		indexes, undecided := deciding(p.Rules, filter.Kinds)
		for _, index := range indexes {
			if refusal, refused := p.refusal(p.Rules[index].Who, s, filter); refused {
				return refusal, true
			}
		}
		if undecided {
			return ReadNotServed, true
		}
	}
	return "", false
}

// refusal is why who, in the policy, refuses filter to s, if it does.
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
			if !isKey(key) || !s.loggedInAs(key) && s.claimed(key) {
				return ReadNeedsRecipientLogin, true
			}
		}
		return "", false
	case AnyModerator:
		if !s.hasLogin() {
			return ReadNeedsLogin, true
		}
		if !s.loggedInAsAny(p.Moderators) {
			return ReadNeedsModerator, true
		}
		return "", false
	}
	return ReadNotServed, true
}

// decidedKinds are the kinds the rule decides; nil for every kind.
func (r ReadRule) decidedKinds() []nostr.Kind {
	return r.Kinds
}
