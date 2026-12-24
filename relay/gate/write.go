package gate

import "github.com/noidme-git/NamusKit/relay/nostr"

// Author is, for writes, a connection logged in as the event's author: its pubkey.
const Author Who = "author"

// WriteRule says who may write the events of some kinds.
type WriteRule struct {
	// Kinds are the kinds the rule decides; nil for every kind.
	Kinds []nostr.Kind
	// Who may write them: Anyone, AnyLogin, Author or NoOne. Any other value refuses, as NoOne does.
	Who Who
}

// WritePolicy decides which events a connection may write (EVENT).
type WritePolicy struct {
	// Rules decide in their order: a kind's rule is the first that names it, or names no kinds. A kind no rule
	// decides is written by no one.
	Rules []WriteRule
	// Operators are the keys whose connections every rule lets write: each a public key as 64 lowercase hex digits.
	Operators []string
}

// WriteDecision is what a WritePolicy decides of one write.
type WriteDecision struct {
	// Refusal is why the write is refused; "" when it may go on.
	Refusal Refusal
}

// Check decides whether s may write event, the event as package nostr's ParseEvent read it: the rules read its kind
// and its pubkey, and the relay behind the gate verifies it. A connection logged in as an operator may write any
// event; any other meets the rule of the event's kind.
func (p WritePolicy) Check(s Session, event nostr.Event) WriteDecision {
	if s.loggedInAsAny(p.Operators) {
		return WriteDecision{}
	}
	index, decided := ruleFor(p.Rules, event.Kind)
	if !decided {
		return WriteDecision{Refusal: WriteNotTaken}
	}
	switch p.Rules[index].Who {
	case Anyone:
	case AnyLogin:
		if !s.hasLogin() {
			return WriteDecision{Refusal: WriteNeedsLogin}
		}
	case Author:
		if !s.loggedInAs(event.PubKey) {
			return WriteDecision{Refusal: WriteNeedsAuthor}
		}
	default:
		return WriteDecision{Refusal: WriteNotTaken}
	}
	return WriteDecision{}
}

// decidedKinds are the kinds the rule decides; nil for every kind.
func (r WriteRule) decidedKinds() []nostr.Kind {
	return r.Kinds
}
