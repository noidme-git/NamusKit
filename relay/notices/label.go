package notices

import (
	"context"
	"slices"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/plans"
)

// labelKind is the kind of a label event (NIP-32).
const labelKind nostr.Kind = 1985

// deletionKind is the kind of a deletion (NIP-09).
const deletionKind nostr.Kind = 5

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

// Unlabel is the deletion (NIP-09, kind 5) that withdraws the operator's labels a plan's unlabel step names, signed by
// signer, the operator's key, and dated at, for the caller to publish so other apps drop them too. Of labels, the
// label events the relay holds, such as a read of the operator's labels in the step's namespace gives, it deletes
// each that is the operator's, signer's own, of the step's word in its namespace, as Label writes one, on one of
// what the step names: an event by its ID, an address or a key. A label it deletes goes whole, as the operator's plans
// withdraw a label on what the step that published it named, such as a hold's held events. Its tags are each label
// it deletes, by its ID, in labels' order, then the kind it deletes (k), 1985; its content is empty, so it never says
// why. It returns false, and no event, when none of labels is one the step withdraws.
//
// It refuses, with an Error, no signer (ErrSigner), a step that isn't an unlabel step package plans takes
// (ErrUnlabel), and a time an event can't give (ErrTime). A refusal from the signer is returned as it is.
func Unlabel(ctx context.Context, signer nostr.Signer, step plans.Step, labels []nostr.Event, at time.Time) (
	nostr.Event, bool, error) {
	switch {
	case signer == nil:
		return nostr.Event{}, false, ErrSigner
	case step.Kind != plans.KindUnlabel:
		return nostr.Event{}, false, ErrUnlabel
	case !isEventTime(at):
		return nostr.Event{}, false, ErrTime
	}
	if _, err := step.MarshalJSON(); err != nil {
		return nostr.Event{}, false, ErrUnlabel
	}
	var tags [][]string
	for _, label := range labels {
		if withdraws(step, signer.PublicKey(), label) &&
			!slices.ContainsFunc(tags, func(tag []string) bool { return tag[1] == label.ID }) {
			tags = append(tags, []string{"e", label.ID})
		}
	}
	if len(tags) == 0 {
		return nostr.Event{}, false, nil
	}
	tags = append(tags, []string{"k", "1985"})
	deletion, err := signer.Sign(ctx, nostr.Event{CreatedAt: at.Unix(), Kind: deletionKind, Tags: tags})
	if err != nil {
		return nostr.Event{}, false, err
	}
	return deletion, true, nil
}

// withdraws reports whether label is one step withdraws: a label event by operator, of step's word in its namespace,
// that names one of what step names.
func withdraws(step plans.Step, operator string, label nostr.Event) bool {
	if label.Kind != labelKind || label.PubKey != operator {
		return false
	}
	has := func(tag ...string) bool {
		return slices.ContainsFunc(label.Tags, func(got []string) bool { return slices.Equal(got, tag) })
	}
	if !has("L", step.Namespace) || !has("l", string(step.Label), step.Namespace) {
		return false
	}
	for name, values := range map[string][]string{"e": step.Events, "a": step.Addresses, "p": step.Keys} {
		for _, value := range values {
			if has(name, value) {
				return true
			}
		}
	}
	return false
}
