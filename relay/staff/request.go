package staff

import (
	"slices"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// request is a request the protocol takes: its op, and the values it gives that the op takes.
type request struct {
	op        Op
	ticket    cases.TicketNumber
	query     Query
	why       string
	banAuthor bool
	ban       Ban
	request   nostr.Event
	change    Change
	ref       cases.SealedRef
}

// wireRequest is a request as strict reads its line, and as a client writes one: a key the line leaves out stays nil,
// and a client leaves out each key it leaves nil.
type wireRequest struct {
	V         *int                `json:"v"`
	Op        *Op                 `json:"op"`
	Ticket    *cases.TicketNumber `json:"ticket,omitempty"`
	State     *cases.State        `json:"state,omitempty"`
	Class     *string             `json:"class,omitempty"`
	Queues    *[]string           `json:"queues,omitempty"`
	Why       *string             `json:"why,omitempty"`
	BanAuthor *bool               `json:"banAuthor,omitempty"`
	Ban       *wireBan            `json:"ban,omitempty"`
	Request   *nostr.Event        `json:"request,omitempty"`
	To        *cases.State        `json:"to,omitempty"`
	Queue     *string             `json:"queue,omitempty"`
	Ref       *cases.SealedRef    `json:"ref,omitempty"`
}

// wireBan is a ban as strict reads it, and as a client writes one.
type wireBan struct {
	Type  *bans.Subject `json:"type"`
	Value *string       `json:"value"`
}

// parseRequest reads line, one JSON object, as a request, strictly, and refuses one that breaks the protocol's
// rules, each refusal at its path, in a strict.Errors.
func parseRequest(line []byte) (request, error) {
	var wire wireRequest
	if err := strict.Decode(line, &wire); err != nil {
		return request{}, err
	}
	var refusals strict.Collector
	if wire.V == nil || *wire.V != Version {
		refusals.Refuse("$.v", UnsupportedVersion)
	}
	if wire.Op == nil {
		refusals.Refuse("$.op", UnknownOp)
		return request{}, refusals.Err()
	}
	takes, needs, isOp := fieldsOf(*wire.Op)
	if !isOp {
		refusals.Refuse("$.op", UnknownOp)
		return request{}, refusals.Err()
	}
	for _, field := range []struct {
		key     string
		isGiven bool
	}{{"ticket", wire.Ticket != nil}, {"state", wire.State != nil}, {"class", wire.Class != nil},
		{"queues", wire.Queues != nil}, {"why", wire.Why != nil}, {"banAuthor", wire.BanAuthor != nil},
		{"ban", wire.Ban != nil}, {"request", wire.Request != nil}, {"to", wire.To != nil},
		{"queue", wire.Queue != nil}, {"ref", wire.Ref != nil}} {
		switch {
		case field.isGiven && !slices.Contains(takes, field.key):
			refusals.Refuse("$."+field.key, NotForThisOp)
		case !field.isGiven && slices.Contains(needs, field.key):
			refusals.Refuse("$."+field.key, NoValue)
		}
	}
	wire.check(&refusals)
	if err := refusals.Err(); err != nil {
		return request{}, err
	}
	return wire.value(), nil
}

// fieldsOf gives the keys op takes, and of those the keys it needs, and whether it's an op the protocol has.
func fieldsOf(op Op) (takes, needs []string, isOp bool) {
	switch op {
	case OpQueue:
		return []string{"state", "class", "queues"}, nil, true
	case OpShow, OpApprove:
		return []string{"ticket"}, []string{"ticket"}, true
	case OpReject:
		return []string{"ticket", "why"}, []string{"ticket", "why"}, true
	case OpTakedown:
		return []string{"ticket", "why", "banAuthor"}, []string{"ticket", "why"}, true
	case OpBan:
		return []string{"ticket", "why", "ban"}, []string{"ticket", "why", "ban"}, true
	case OpVanish:
		return []string{"request"}, []string{"request"}, true
	case OpTicket:
		return []string{"ticket", "to", "queue"}, []string{"ticket"}, true
	case OpEvidence:
		return []string{"ticket", "ref"}, []string{"ticket", "ref"}, true
	}
	return nil, nil, false
}

// check records the refusals of the values the request gives, each at its path.
func (w wireRequest) check(refusals *strict.Collector) {
	if w.State != nil && !slices.Contains([]cases.State{cases.Received, cases.Acknowledged, cases.Held,
		cases.Reviewing}, *w.State) {
		refusals.Refuse("$.state", NotAwaiting)
	}
	if w.Why != nil && !bans.IsReasonID(*w.Why) {
		refusals.Refuse("$.why", NotAReason)
	}
	if w.Ban != nil {
		switch {
		case w.Ban.Type == nil:
			refusals.Refuse("$.ban.type", NoValue)
		case !slices.Contains([]bans.Subject{bans.Key, bans.Network, bans.Address, bans.Event, bans.Hash,
			bans.Device}, *w.Ban.Type):
			refusals.Refuse("$.ban.type", NotABan)
		}
		if w.Ban.Value == nil {
			refusals.Refuse("$.ban.value", NoValue)
		}
	}
	if w.To != nil && !slices.Contains([]cases.State{cases.Acknowledged, cases.Reviewing, cases.Decided,
		cases.Closed}, *w.To) {
		refusals.Refuse("$.to", NotAMove)
	}
	if *w.Op == OpTicket && (w.To == nil) == (w.Queue == nil) {
		refusals.Refuse("$", OneChange)
	}
	if w.Ref != nil && *w.Ref == "" {
		refusals.Refuse("$.ref", NoValue)
	}
}

// value is the request the wire request gives, once check has found nothing to refuse.
func (w wireRequest) value() request {
	r := request{op: *w.Op}
	if w.Ticket != nil {
		r.ticket = *w.Ticket
	}
	if w.State != nil {
		r.query.State = *w.State
	}
	if w.Class != nil {
		r.query.Class = *w.Class
	}
	if w.Queues != nil {
		r.query.Queues = *w.Queues
	}
	if w.Why != nil {
		r.why = *w.Why
	}
	if w.BanAuthor != nil {
		r.banAuthor = *w.BanAuthor
	}
	if w.Ban != nil {
		r.ban = Ban{Type: *w.Ban.Type, Value: *w.Ban.Value}
	}
	if w.Request != nil {
		r.request = *w.Request
	}
	if w.To != nil {
		r.change.To = *w.To
	}
	if w.Queue != nil {
		r.change.Queue = *w.Queue
	}
	if w.Ref != nil {
		r.ref = *w.Ref
	}
	return r
}
