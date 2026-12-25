package monitor

import (
	"bytes"
	"context"
	"slices"
	"strconv"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

// largestKind is the largest event kind (NIP-01).
const largestKind nostr.Kind = 65535

// Accepted is a canary of a relay's writes and its store: it signs an event of kind, a kind the relay accepts, which
// names the monitor's key in its one p tag, so a relay that gives such a kind only to its recipient gives it back, and
// expires after the Relay's Lifetime (NIP-40); publishes it; and reads it back on a new connection, by its ID, kind and
// p tag. It passes when the relay takes the event and gives it back as it was signed. It logs in when the relay, or a
// gate in front of it, asks. It returns ErrOptions for no name; a kind out of range, or one relays pass on and never
// store (20000 to 29999, NIP-01), which no relay gives back; or a Relay it can't reach: no message limit or signer, a
// lifetime below zero, or a URL ws.CheckURL refuses.
func Accepted(name string, relay Relay, kind nostr.Kind) (Canary, error) {
	if err := checkSocket(name, relay, kind); err != nil {
		return Canary{}, err
	}
	if kind.Class() == nostr.Ephemeral {
		return Canary{}, ErrOptions
	}
	return Canary{Name: name, Check: func(ctx context.Context) error {
		event, err := canaryEvent(ctx, relay, kind)
		if err != nil {
			return err
		}
		if err := publish(ctx, relay, event, "the relay refused the canary event"); err != nil {
			return err
		}
		reader, err := open(ctx, relay)
		if err != nil {
			return err
		}
		defer reader.close()
		me := relay.Signer.PublicKey()
		events, err := reader.query(ctx, nostr.Filter{IDs: []string{event.ID}, Kinds: []nostr.Kind{kind},
			Tags: map[string][]string{"p": {me}}})
		if err != nil {
			return err
		}
		if !holds(events, event) {
			return failed("the relay didn't give the canary event back", nil)
		}
		return nil
	}}, nil
}

// holds reports whether events hold event as it was signed: the same JSON, byte for byte.
func holds(events []nostr.Event, event nostr.Event) bool {
	sent, _ := event.MarshalJSON()
	return slices.ContainsFunc(events, func(e nostr.Event) bool {
		got, _ := e.MarshalJSON()
		return bytes.Equal(got, sent)
	})
}

// Refused is a canary of a relay's write policy: it signs an event of kind, a kind the relay's policy refuses, made as
// Accepted makes its event, and publishes it. It passes when the relay refuses the event with refusal, the reason the
// policy's profile gives that kind: the same code, words, rule and field, whatever retry it gives. It logs in when the
// relay asks. It reads nothing back, so its kind may be one relays never store. It returns ErrOptions for no name, a
// kind out of range, a Relay Accepted can't reach, or a refusal that Validate refuses.
func Refused(name string, relay Relay, kind nostr.Kind, refusal nostr.Reason) (Canary, error) {
	if err := checkSocket(name, relay, kind); err != nil {
		return Canary{}, err
	}
	if refusal.Validate() != nil {
		return Canary{}, ErrOptions
	}
	return Canary{Name: name, Check: func(ctx context.Context) error {
		event, err := canaryEvent(ctx, relay, kind)
		if err != nil {
			return err
		}
		writer, err := open(ctx, relay)
		if err != nil {
			return err
		}
		defer writer.close()
		answer, err := writer.publish(ctx, event)
		switch {
		case err != nil:
			return err
		case answer.Accepted:
			return failed("the relay took a kind its policy refuses", nil)
		}
		reason, err := nostr.ParseReason(answer.Text)
		if err != nil || reason.Code != refusal.Code || reason.Words != refusal.Words || reason.Rule != refusal.Rule ||
			reason.Field != refusal.Field {
			return failed("the relay refused the kind with another reason than its profile's"+codeOf(answer.Text), nil)
		}
		return nil
	}}, nil
}

// Login is a canary of a gate in front of a relay, which asks each connection to log in (NIP-42): it waits for the
// gate's challenge and logs in over it with the Relay's signer, and passes when the gate takes the login. A gate that
// sends no challenge fails it at the monitor's time limit. It returns ErrOptions for no name, or a Relay Accepted
// can't reach.
func Login(name string, gate Relay) (Canary, error) {
	if err := checkSocket(name, gate, 0); err != nil {
		return Canary{}, err
	}
	return Canary{Name: name, Check: func(ctx context.Context) error {
		session, err := open(ctx, gate)
		if err != nil {
			return err
		}
		defer session.close()
		return session.login(ctx)
	}}, nil
}

// checkSocket refuses a canary over a socket that can't run: no name, a kind out of range, or a Relay it can't reach.
func checkSocket(name string, relay Relay, kind nostr.Kind) error {
	if name == "" || !isKind(kind) || relay.check() != nil {
		return ErrOptions
	}
	return nil
}

// isKind reports whether kind is an event kind: 0 to 65535 (NIP-01).
func isKind(kind nostr.Kind) bool {
	return kind >= 0 && kind <= largestKind
}

// canaryEvent is a canary event of kind, signed by the relay's signer and dated now on its clock: it names the
// monitor's key in its one p tag, has no content, and expires after the relay's lifetime.
func canaryEvent(ctx context.Context, relay Relay, kind nostr.Kind) (nostr.Event, error) {
	now := relay.clock().Now()
	expires := strconv.FormatInt(now.Add(relay.lifetime()).Unix(), 10)
	event, err := relay.Signer.Sign(ctx, nostr.Event{Kind: kind, CreatedAt: now.Unix(),
		Tags: [][]string{{"p", relay.Signer.PublicKey()}, {"expiration", expires}}})
	if err != nil {
		return nostr.Event{}, failed("the monitor's key signed no canary event", err)
	}
	return event, nil
}

// publish publishes event on a connection of its own, and fails with refused and the reason's code when the relay
// refuses it.
func publish(ctx context.Context, relay Relay, event nostr.Event, refused string) error {
	writer, err := open(ctx, relay)
	if err != nil {
		return err
	}
	defer writer.close()
	answer, err := writer.publish(ctx, event)
	switch {
	case err != nil:
		return err
	case !answer.Accepted:
		return failed(refused+codeOf(answer.Text), nil)
	}
	return nil
}
