package staff

import (
	"context"
	"encoding/json"
	"errors"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// RequestKind is the kind of the event each request travels in: the staff channel's own, which no relay is ever
// sent. It's of NIP-01's ephemeral range, so a relay given one by mistake passes it on and keeps nothing.
const RequestKind nostr.Kind = 24901

// Window is how far a request's created_at may be from the worker's time, before it or after it: five minutes, room
// for the clocks of the member's machine and the worker's to drift apart.
const Window = 5 * time.Minute

// MostLine is the longest a line may be, in bytes, before its newline: room for the event a request of MostRequest
// bytes travels in, its content escaped as JSON may write it.
const MostLine = 8 * MostRequest

// The problems a line that isn't a request the member signed is refused with, beside nostr's WrongID and
// BadSignature and the refusals of a line that isn't an event. Each says what's wrong, never with what.
const (
	// NotARequest is an event of another kind than RequestKind.
	NotARequest strict.Problem = "not a staff request: an event of the staff channel's kind"
	// NotTheMembers is a request signed by another key than the one of the member the session is for.
	NotTheMembers strict.Problem = "not signed by the member the session is for"
	// OutsideWindow is a request made further from the worker's time than Window, before it or after it.
	OutsideWindow strict.Problem = "made too far from the worker's time: more than 5 minutes before or after it"
	// NoTags is a request's event that has tags: its content says all it asks.
	NoTags strict.Problem = "a staff request's event has no tags"
)

// Member is who a session is for, as the transport that opens it knows them: as the operator's stores name them, and
// by the public key that signs their requests, which the operator's configuration gives for them.
type Member struct {
	// By is the member as the stores name them: "staff:" and their identity.
	By string
	// Key is the public key that signs their requests, as 64 lowercase hex digits.
	Key string
}

// openRequest reads line as a request the member whose key is key signed, at now: an event of RequestKind, with no
// tags, signed by key, made within Window of now, whose content, at most MostRequest bytes, is the request; and gives
// that content. It refuses any other line, each problem at its path, in a strict.Errors: the event's own refusals
// first, then its kind, key, time, tags and length, and last its ID and signature, which cost the most to check.
func openRequest(line []byte, key string, now time.Time) ([]byte, error) {
	event, err := nostr.ParseEvent(line)
	if err != nil {
		return nil, err
	}
	var refusals strict.Collector
	if event.Kind != RequestKind {
		refusals.Refuse("$.kind", NotARequest)
	}
	if event.PubKey != key {
		refusals.Refuse("$.pubkey", NotTheMembers)
	}
	if skew := now.Sub(time.Unix(event.CreatedAt, 0)); skew > Window || skew < -Window {
		refusals.Refuse("$.created_at", OutsideWindow)
	}
	if len(event.Tags) > 0 {
		refusals.Refuse("$.tags", NoTags)
	}
	if len(event.Content) > MostRequest {
		refusals.Refuse("$.content", TooLong)
	}
	if err := refusals.Err(); err != nil {
		return nil, err
	}
	err = event.Verify()
	switch {
	case err == nil:
		return []byte(event.Content), nil
	case errors.Is(err, nostr.WrongID):
		return nil, strict.Errors{{Path: "$.id", Problem: nostr.WrongID}}
	}
	return nil, strict.Errors{{Path: "$.sig", Problem: nostr.BadSignature}}
}

// signRequest is the line request travels in, without its newline, as the member whose key signer holds signs it at
// made: an event of RequestKind, with no tags, whose content is request. It returns the signer's error, and no line,
// when signer can't sign.
func signRequest(ctx context.Context, signer nostr.Signer, request []byte, made time.Time) ([]byte, error) {
	event, err := signer.Sign(ctx, nostr.Event{CreatedAt: made.Unix(), Kind: RequestKind, Content: string(request)})
	if err != nil {
		return nil, err
	}
	return json.Marshal(event)
}
