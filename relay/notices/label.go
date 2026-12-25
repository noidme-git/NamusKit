package notices

import (
	"context"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/plans"
)

// labelKind is the kind of a label event (NIP-32).
const labelKind nostr.Kind = 1985

// Label is the operator's public label that a plan's label step publishes (NIP-32, kind 1985), signed by signer, the
// operator's key, and dated at, for the caller to publish so other apps can honour it. Its tags are the step's
// namespace, its word in that namespace, and then what it labels, in the step's order: each event by its ID, each
// address and each key. It says only what happened, removed, held or warning, and never why: its content is empty,
// and no tag gives a reason, which travels only in private notices. A hold's label, as package plans writes its step,
// names the held events by their IDs alone, and no address or key, so it tells that an event is held only to whoever
// knows its ID already, as its author, its reporter and anyone who saw it before the hold do.
//
// It refuses, with an Error, no signer (ErrSigner), a step that isn't a label step package plans takes (ErrLabel),
// and a time an event can't give (ErrTime). A refusal from the signer is returned as it is.
func Label(ctx context.Context, signer nostr.Signer, step plans.Step, at time.Time) (nostr.Event, error) {
	switch {
	case signer == nil:
		return nostr.Event{}, ErrSigner
	case step.Kind != plans.KindLabel:
		return nostr.Event{}, ErrLabel
	case !isEventTime(at):
		return nostr.Event{}, ErrTime
	}
	if _, err := step.MarshalJSON(); err != nil {
		return nostr.Event{}, ErrLabel
	}
	tags := [][]string{{"L", step.Namespace}, {"l", string(step.Label), step.Namespace}}
	for _, id := range step.Events {
		tags = append(tags, []string{"e", id})
	}
	for _, address := range step.Addresses {
		tags = append(tags, []string{"a", address})
	}
	for _, key := range step.Keys {
		tags = append(tags, []string{"p", key})
	}
	return signer.Sign(ctx, nostr.Event{CreatedAt: at.Unix(), Kind: labelKind, Tags: tags})
}
