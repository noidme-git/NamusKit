package notices

import (
	"encoding/base64"

	"github.com/noidme-git/NamusKit/relay/cases"
)

// pushOperation is the push relay's operation that pushes to the device a pass names.
const pushOperation = "push"

// PushRequest is a request to an operator's push relay, as package pushclient's Client.Send takes it: an operation
// and its fields, which the client sends with the request's ID and time, sealed to the relay.
type PushRequest struct {
	// Op is the operation the push relay runs: push, which pushes to the device a pass names.
	Op string
	// Fields are the operation's fields, as JSON writes them: for a push, the template that makes it, as t; the pass
	// whose device it goes to, as to; and the collapse ID it asks for, as cid.
	Fields map[string]any
}

// DecisionPush is the push that wakes the device of the author of what c is about, so it fetches the notice of a
// decision on it that waits for them (AuthorNotice): a request in the page's decision template
// (Options.DecisionTemplate), through pass, for the caller to send to the operator's push relay. pass is the pass the
// author gave the operator for its decisions when they posted, as bytes only the push relay opens; the request
// carries it as the push relay reads a pass, base64url with no padding. It asks for the case's ticket number as its
// collapse ID, so a newer decision on the case replaces the one before on the device, and a step run again shows no
// second alert.
//
// It says only that a notice waits: the decision's outcome, reason and appeal travel in the notice alone, and the
// push names no key. Of the case it gives the ticket number alone, which reveals nothing of the case to someone who
// has it, such as the device's push provider.
//
// It refuses, with an Error, a push the page names no template for, or with no pass (ErrPush), and a case package
// cases refuses to write, such as one with no ID (ErrCase).
func (n *Notices) DecisionPush(c cases.Case, pass []byte) (PushRequest, error) {
	if n.decision == "" || len(pass) == 0 {
		return PushRequest{}, ErrPush
	}
	if _, err := c.MarshalJSON(); err != nil {
		return PushRequest{}, ErrCase
	}
	return PushRequest{Op: pushOperation, Fields: map[string]any{
		"t":   n.decision,
		"to":  map[string]any{"pass": base64.RawURLEncoding.EncodeToString(pass)},
		"cid": cases.TicketNumberOf(c.ID).String(),
	}}, nil
}
