package policy

import (
	"strings"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

// Action is what a relay does with an event: the answer a rule gives, and the one its chain decides.
type Action string

// The actions. Their text is what a relay's log and counts name them by. The zero Action is none of them.
const (
	// Accept stores the event. A rule that accepts gives no objection, so the chain goes on to its next rule: no
	// rule can let an event past the rules after it.
	Accept Action = "accept"
	// Reject refuses the event, and tells its sender why.
	Reject Action = "reject"
	// ShadowReject refuses the event, and tells its sender it was stored. Its reason is for the relay's own counts:
	// the sender never reads it.
	ShadowReject Action = "shadowReject"
	// Hold keeps the event out of the relay until a moderator decides, and tells its sender it waits for review, so
	// its sender doesn't send it again.
	Hold Action = "hold"
)

// holdFamily starts every rule a hold gives: "hold." and why the event waits.
const holdFamily = "hold."

// DefaultHeldWords are the words a hold gives when its profile gives none.
const DefaultHeldWords = "held for review"

// HoldFor is the verdict that holds an event for review because of why, such as "new-key": restricted, in
// DefaultHeldWords, with the rule "hold." and why, as in "restricted: held for review [hold.new-key]". why is
// lowercase letters, digits, "." and "-", as a rule is written. A chain answers every hold in its profile's words for
// holds, so a rule that holds names only why.
func HoldFor(why string) Verdict {
	return Verdict{Action: Hold, Reason: nostr.Reason{Code: nostr.CodeRestricted, Words: DefaultHeldWords,
		Rule: holdFamily + why}}
}

// Verdict is an answer about one event: what to do with it, and, unless it accepts, why. A refusal's reason is
// what its sender reads; a hold's is restricted, with a rule in the hold family, "hold." and why it waits, as in
// "restricted: held for review [hold.new-key]", which HoldFor makes. An acceptance has no reason.
type Verdict struct {
	// Action is what to do with the event.
	Action Action
	// Reason is why; the zero Reason for an acceptance.
	Reason nostr.Reason
}

// String is the verdict's text, its reason as nostr.Reason writes it, and empty for an acceptance.
func (v Verdict) String() string {
	if v.Action == Accept {
		return ""
	}
	return v.Reason.String()
}

// Error is a refusal of this package's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

// NotAVerdict is a verdict its sender would misread, or couldn't read at all.
const NotAVerdict Error = "policy: not a verdict a client reads as it's meant"

// Validate returns NotAVerdict unless the verdict is one of the four actions, with a reason its sender reads as it's
// meant:
//
//   - an acceptance has no reason;
//   - a refusal's reason validates (nostr.Reason.Validate), and neither says the relay has the event (duplicate), nor
//     that no one was listening to it (mute, NIP-01's word for an ephemeral event the relay ignored), which isn't a
//     rule's refusal, nor reads as a hold (restricted, with a rule in the hold family), since a client stops sending
//     an event the relay has or holds;
//   - a hold's reason validates, is restricted, and has a rule in the hold family that says why: "hold.new-key".
func (v Verdict) Validate() error {
	reason := v.Reason
	var valid bool
	switch v.Action {
	case Accept:
		valid = reason == nostr.Reason{}
	case Reject, ShadowReject:
		valid = reason.Validate() == nil && reason.Code != nostr.CodeDuplicate && reason.Code != nostr.CodeMuted &&
			!isHold(reason)
	case Hold:
		valid = reason.Validate() == nil && isHold(reason)
	}
	if !valid {
		return NotAVerdict
	}
	return nil
}

// isHold reports whether a reason reads as a hold: restricted, with a rule in the hold family that says why.
func isHold(reason nostr.Reason) bool {
	why, inFamily := strings.CutPrefix(reason.Rule, holdFamily)
	return reason.Code == nostr.CodeRestricted && inFamily && why != ""
}
