package cases

import (
	"slices"
	"time"
)

// State is where a case stands. A case opens received; the operator acknowledges it, may hold what it's about
// while it looks, reviews it and decides it, and closes it once nothing more will happen.
type State string

// The six states of a case.
const (
	// Received is a case the operator has, and hasn't yet acknowledged.
	Received State = "received"
	// Acknowledged is a case the operator has told its reporter it has.
	Acknowledged State = "acknowledged"
	// Held is a case whose subject is held out of sight until it's decided.
	Held State = "held"
	// Reviewing is a case someone is looking at.
	Reviewing State = "reviewing"
	// Decided is a case the operator has decided.
	Decided State = "decided"
	// Closed is a case done with: nothing more will happen.
	Closed State = "closed"
)

// isKnown reports whether the state is one of the six.
func (s State) isKnown() bool {
	switch s {
	case Received, Acknowledged, Held, Reviewing, Decided, Closed:
		return true
	}
	return false
}

// CanMove reports whether a case standing in from may move to to. A case is acknowledged before anything else; once
// acknowledged it may be held, reviewed or decided; held, reviewed or decided; reviewed, held again or decided; and
// once decided, appealed (moved back to reviewing) or closed. A closed case moves nowhere, and no state moves to
// itself.
func CanMove(from, to State) bool {
	switch from {
	case Received:
		return to == Acknowledged
	case Acknowledged:
		return to == Held || to == Reviewing || to == Decided
	case Held:
		return to == Reviewing || to == Decided
	case Reviewing:
		return to == Held || to == Decided
	case Decided:
		return to == Reviewing || to == Closed
	}
	return false
}

// Move is the case moved to to at the time at, kept to the second, in UTC: a copy whose trail has the step added,
// leaving c as it was. It returns NotAMove, and no case, for a move CanMove refuses or a case with no trail to move
// from; BadTime for a time before 1970 or after 2^53 − 1 seconds; and EarlierStep for a time before the case's last
// step.
func (c Case) Move(to State, at time.Time) (Case, error) {
	if len(c.Trail) == 0 || !CanMove(c.State(), to) {
		return Case{}, NotAMove
	}
	if !isTime(at.Unix()) {
		return Case{}, BadTime
	}
	at = time.Unix(at.Unix(), 0).UTC()
	if at.Before(c.Trail[len(c.Trail)-1].At) {
		return Case{}, EarlierStep
	}
	c.Trail = append(slices.Clip(c.Trail), Step{State: to, At: at})
	return c, nil
}

// TicketState is where a case stands as the reporter's device names a ticket's states. The device has two more of
// its own, for a ticket before a case opens: waiting, before it's sent, and failed, when it's refused.
type TicketState string

// The ticket states a case gives.
const (
	// TicketSent is a case received and not yet acknowledged.
	TicketSent TicketState = "sent"
	// TicketAcknowledged is a case acknowledged, and held or reviewed, before its first decision.
	TicketAcknowledged TicketState = "acknowledged"
	// TicketDecided is a case decided.
	TicketDecided TicketState = "decided"
	// TicketAppealed is a case appealed after a decision, and held or reviewed again.
	TicketAppealed TicketState = "appealed"
	// TicketClosed is a case closed.
	TicketClosed TicketState = "closed"
)

// TicketState is the ticket state the case's state maps to: held and reviewing are acknowledged before the case's
// first decision, and appealed after it. It's empty for a case with no trail.
func (c Case) TicketState() TicketState {
	switch c.State() {
	case Received:
		return TicketSent
	case Acknowledged:
		return TicketAcknowledged
	case Held, Reviewing:
		for _, step := range c.Trail {
			if step.State == Decided {
				return TicketAppealed
			}
		}
		return TicketAcknowledged
	case Decided:
		return TicketDecided
	case Closed:
		return TicketClosed
	}
	return ""
}
