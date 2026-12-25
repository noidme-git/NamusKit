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

// Vanish is a request to vanish (NIP-62), with what the operator's open cases and orders hold of the key's,
// which a vanishing keeps.
type Vanish struct {
	// Case is the data-rights case the request opened: its reason is why, and its ID gives the ticket. Its subject,
	// when it gives one, is the request's key.
	Case cases.Case
	// Request is the request: an event of kind 62, signed by the key that vanishes, whose relay tags name one of the
	// instance's relays or ALL_RELAYS.
	Request nostr.Event
	// Keep are the cases that hold something of the key's, open tickets and orders, each with what the operator's
	// tools found it holds: all of it is sealed for the case before anything goes, so the vanishing doesn't take what
	// a case must keep.
	Keep []KeptCase
}

// KeptCase is a case a vanishing keeps, with what the operator's tools found it holds of the key's beyond what its
// subject names, which the vanishing would take too.
type KeptCase struct {
	// Case is the case: an open ticket or an order about something of the key's, never the vanishing's own, which
	// would keep all the vanishing erases.
	Case cases.Case
	// Held are the key's events, by ID, that the hold store holds for the case, held while it's looked at: the
	// vanishing makes the policy forget the key's held events, and the hold store keeps their only copy.
	Held []string
	// Blobs are the blobs the case holds, by SHA-256: the photos its subject's events name, or, for a case about the
	// key, every blob the key owns; the vanishing ends the key's ownership of them, and a blob goes once no key owns
	// it.
	Blobs []string
}

// Plan is the vanishing's plan on the instance in. Its steps, in order, leaving out those for a module the instance
// doesn't run, and a seal's blobs on one with no blob server:
//
//  1. deny: a vanished ban of the key, first, so nothing the key published up to the request is taken again, while
//     the rest runs or after. It's dated a second after the request, since the ban list refuses only events dated
//     before a vanishing, so it refuses every event the deletion removes, those of the request's own second too;
//  2. seal: all each kept case holds, sealed for that case: what it's about, with the gift wraps to the key for a
//     case about the key, and its held events and its blobs;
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
// (ErrSubject); a kept case that's the vanishing's own, with no ID, about nothing, or about another key's address or
// key (ErrKeep); and a kept case's held event or blob that isn't 64 lowercase hex digits (ErrValue).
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
		seal, err := v.keptSeal(kept)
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

// keptSeal is the seal, for a kept case, of all it holds of the vanishing key's: what it's about, with the gift wraps
// to the key for a case about the key, then its held events and its blobs, each once. It refuses, with ErrKeep, the
// vanishing's own case, a case with no ID, about nothing or a value not of its type, or about another key's address
// or another key; and, with ErrValue, a held event's ID or a blob's hash that isn't 64 lowercase hex digits.
func (v Vanish) keptSeal(kept KeptCase) (Step, error) {
	key, c := v.Request.PubKey, kept.Case
	if c.ID == "" || c.ID == v.Case.ID {
		return Step{}, ErrKeep
	}
	seal := Step{Kind: KindSeal, Ticket: cases.TicketNumberOf(c.ID).String()}
	subject := c.Subject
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
		seal.Keys, seal.WrapsTo = []string{key}, []string{key}
	case cases.SubjectBlob:
		seal.Blobs = []string{subject.Value}
	default:
		return Step{}, ErrKeep
	}
	if (subject.Type == cases.SubjectEvent || subject.Type == cases.SubjectBlob) && !isHex64(subject.Value) {
		return Step{}, ErrKeep
	}
	if slices.ContainsFunc(slices.Concat(kept.Held, kept.Blobs), func(value string) bool { return !isHex64(value) }) {
		return Step{}, ErrValue
	}
	seal.Events, seal.Blobs = union(seal.Events, kept.Held), union(seal.Blobs, kept.Blobs)
	return seal, nil
}
