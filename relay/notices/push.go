package notices

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"

	"github.com/noidme-git/NamusKit/relay/cases"
)

// pushOperation is the push relay's operation that pushes to the device a pass names.
const pushOperation = "push"

// collapseIDSize is how many bytes of its HMAC a decision push's collapse ID keeps: 16, which hex writes as 32 digits,
// well within the 64 bytes a push provider takes.
const collapseIDSize = 16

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
// carries it as the push relay reads a pass, base64url with no padding.
//
// It asks for a collapse ID made from the case and the pass: the first 16 bytes of HMAC-SHA-256 of the case's ticket
// number, as its String writes it, under pass, in lowercase hex. So a newer decision on the case replaces the one
// before on the device, a step run again shows no second alert, and the author's device, which holds its pass and
// reads the ticket number in the notice, can make the ID too.
//
// It says only that a notice waits: the decision's outcome, reason and appeal travel in the notice alone, and the
// push names no key. Nor does it give the ticket number, which a reporter works out from their report: the device's
// push provider sees the collapse ID beside the device, so a ticket number there would let whoever holds the
// provider's records and the report find the device of the person reported. No one can make the collapse ID without
// the pass, which only the author, the operator and its push relay hold.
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
		"cid": decisionCollapseID(cases.TicketNumberOf(c.ID), pass),
	}}, nil
}

// decisionCollapseID is the collapse ID of a decision push about the case whose ticket number is ticket, through
// pass: the first collapseIDSize bytes of HMAC-SHA-256 of the ticket number's text under pass, in lowercase hex.
func decisionCollapseID(ticket cases.TicketNumber, pass []byte) string {
	mac := hmac.New(sha256.New, pass)
	mac.Write([]byte(ticket.String()))
	return hex.EncodeToString(mac.Sum(nil)[:collapseIDSize])
}
