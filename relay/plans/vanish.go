package plans

import (
	"slices"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// vanishKind is a request to vanish (NIP-62).
const vanishKind nostr.Kind = 62

// allRelays is the relay tag's value that asks every relay at once (NIP-62).
const allRelays = "ALL_RELAYS"

// Vanish is a request to vanish (NIP-62, M-5), with what the operator's open cases and orders hold of the key's,
// which a vanishing keeps.
type Vanish struct {
	// Case is the data-rights case the request opened: its reason is why, and its ID gives the ticket. Its subject,
	// when it gives one, is the request's key.
	Case cases.Case
	// Request is the request: an event of kind 62, signed by the key that vanishes, whose relay tags name one of the
	// instance's relays or ALL_RELAYS.
	Request nostr.Event
	// Keep are the cases that hold something of the key's, open tickets and orders: what each is about is sealed for
	// it before anything goes, so the vanishing doesn't take what a case must keep.
	Keep []cases.Case
}

// Plan is the vanishing's plan on the instance in. Its steps, in order, leaving out those for a module the instance
// doesn't run, and a seal's blobs on one with no blob server:
//
//  1. deny: a vanished ban of the key, first, so nothing the key published up to the request is taken again, while
//     the rest runs or after. It's dated a second after the request, since the ban list refuses only events dated
//     before a vanishing, so it refuses every event the deletion removes, those of the request's own second too;
//  2. seal: what each kept case is about, sealed for that case;
//  3. delete-events: every event by the key, and every gift wrap tagged to it, dated at or before the request;
//  4. delete-blobs: the key's ownership of every blob it uploaded by then;
//  5. forget: the policy's quotas and held events of the key's;
//  6. evict: the key, from search;
//  7. forget: the passes the push relay binds to the key;
//  8. move: the case is decided.
//
// It refuses only with an Error. It checks the request itself, since the plan deletes all the key has: an event that
// isn't of kind 62 is ErrNotVanish; one dated before a second after 1970 began, or so late that its vanished ban
// would be dated past 2^53 − 1 seconds, ErrDate; one whose ID or signature doesn't verify, ErrUnsigned; and one that
// names neither one of the instance's relays nor ALL_RELAYS, ErrNotThisRelay. It refuses too an instance a plan
// can't be made for; a case with no ID, a reason the ban list can't write, or a subject that isn't the key
// (ErrSubject); and a kept case with no ID, about nothing, or about another key's address or key (ErrKeep).
func (v Vanish) Plan(in Instance) (Plan, error) {
	plan, err := planFor(v.Case, in)
	if err != nil {
		return Plan{}, err
	}
	request := v.Request
	if request.Kind != vanishKind {
		return Plan{}, ErrNotVanish
	}
	if !isTime(request.CreatedAt) || !isTime(request.CreatedAt+1) {
		return Plan{}, ErrDate
	}
	if request.Verify() != nil {
		return Plan{}, ErrUnsigned
	}
	if !slices.ContainsFunc(request.TagValues("relay"), func(relay string) bool {
		return relay == allRelays || in.answersAt(relay)
	}) {
		return Plan{}, ErrNotThisRelay
	}
	key := request.PubKey
	if subject := v.Case.Subject; subject != (cases.Subject{}) &&
		subject != (cases.Subject{Type: cases.SubjectKey, Value: key}) {
		return Plan{}, ErrSubject
	}
	vanished := time.Unix(request.CreatedAt, 0).UTC()
	steps := []Step{{Kind: KindDeny, Bans: []Ban{{Type: bans.Vanished, Value: key, At: vanished.Add(time.Second)}}}}
	for _, kept := range v.Keep {
		seal, err := keptSeal(kept, key)
		if err != nil {
			return Plan{}, err
		}
		steps = append(steps, seal)
	}
	steps = append(steps,
		Step{Kind: KindDeleteEvents, Keys: []string{key}, WrapsTo: []string{key}, Until: vanished},
		Step{Kind: KindDeleteBlobs, Keys: []string{key}, Until: vanished},
		Step{Kind: KindForget, Module: ModulePolicy, Keys: []string{key}},
		Step{Kind: KindEvict, Keys: []string{key}},
		Step{Kind: KindForget, Module: ModulePush, Keys: []string{key}},
		Step{Kind: KindMove, To: cases.Decided})
	return finished(plan, in, steps)
}

// keptSeal is the seal of what a kept case is about, for that case. It refuses, with ErrKeep, a case with no ID,
// about nothing or a value not of its type, or about another key's address or another key.
func keptSeal(kept cases.Case, key string) (Step, error) {
	if kept.ID == "" {
		return Step{}, ErrKeep
	}
	seal := Step{Kind: KindSeal, Ticket: cases.TicketNumberOf(kept.ID).String()}
	subject := kept.Subject
	switch subject.Type {
	case cases.SubjectEvent:
		seal.Events = []string{subject.Value}
	case cases.SubjectAddress:
		address, err := nostr.ParseAddress(subject.Value)
		if err != nil || !isAddress(subject.Value) || address.PubKey != key {
			return Step{}, ErrKeep
		}
		seal.Addresses = []string{subject.Value}
	case cases.SubjectKey:
		if subject.Value != key {
			return Step{}, ErrKeep
		}
		seal.Keys = []string{subject.Value}
	case cases.SubjectBlob:
		seal.Blobs = []string{subject.Value}
	default:
		return Step{}, ErrKeep
	}
	if (subject.Type == cases.SubjectEvent || subject.Type == cases.SubjectBlob) && !isHex64(subject.Value) {
		return Step{}, ErrKeep
	}
	return seal, nil
}
