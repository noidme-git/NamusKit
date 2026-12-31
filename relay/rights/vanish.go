package rights

import (
	"context"
	"encoding/json"
	"errors"
	"slices"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/plans"
)

// vanishPrefix begins the ID of each case a request to vanish opens, the request's ID after it, under
// cases.RightsIDPrefix, which no case from outside takes (see Cases): a request to vanish that names every relay is
// public, and a reporter who saw it first could otherwise take its ticket number, which Vanish would then refuse
// (ErrTaken) every time.
const vanishPrefix = cases.RightsIDPrefix + "vanish/"

// Vanish honours a request to vanish (NIP-62): an event of kind 62, signed by the key that vanishes, naming one of
// the instance's relays or every relay. It returns the ticket number of the request's case once the request has
// been carried out:
//
//  1. It checks the request as its plan does (plans.Vanish), before it opens or keeps anything.
//  2. It keeps the key's registration record in the sealed store (RegistrationRecord): the key, its devices, when
//     the relay first and last saw it, the ticket numbers of the cases about it, and when it vanished; before
//     anything goes, so the record holds what the vanishing then forgets.
//  3. It opens the request's case: a data-rights case about the key, for ReasonVanish, on Class's clock, with the
//     record as its evidence; and acknowledges it.
//  4. It asks Holdings what each case it keeps holds beyond its subject: every case about the key that's open, but
//     data-rights requests, and every order, whatever state it stands in. Each holds the key's events the hold store
//     holds for it and the blobs the case store traces to it, such as its photos; one about the key itself, every
//     blob the key owns too.
//  5. It runs the vanishing's plan on the executor, which seals all each kept case holds for it before anything goes:
//     what it's about, the gift wraps to the key for one about the key, and what Holdings said. The plan bans the
//     key's events dated up to the request first, so a copy sent again is refused; then deletes its events and the
//     gift wraps to it dated up to the request, its blobs, what the policy, search and the push relay keep of it;
//     and, last, decides the case.
//
// A request taken again finds its case: a decided one has been carried out, and Vanish does nothing more; any other
// runs its plan again, each step of which changes nothing it has done. One taken twice at once is carried out once:
// the executor refuses the later plan, whose case the first has decided. A request the plan refuses is plans'
// ErrNotVanish, ErrDate, ErrUnsigned or ErrNotThisRelay, and nothing is opened or kept: taken again, it's refused
// again. A case under the request's ticket number that isn't the request's is ErrTaken. A case the store opened off
// the request's period, on a table Clocks didn't make, is ErrPeriod, and nothing runs; taken again, the request goes
// on with it. An event's ID or a blob's hash Holdings gives that isn't 64 lowercase hex digits is plans' ErrValue, and
// nothing runs. Another plans.Error is the instance's, which Options gave; any other error is the stores', Holdings'
// among them, or the executor's, and the request is to be taken again later.
func (r *Rights) Vanish(ctx context.Context, request nostr.Event) (cases.TicketNumber, error) {
	key := request.PubKey
	asked := cases.Case{ID: vanishPrefix + request.ID, Kind: cases.Rights, Reason: ReasonVanish, Class: Class,
		Subject: cases.Subject{Type: cases.SubjectKey, Value: key}}
	if _, err := (plans.Vanish{Case: asked, Request: request}).Plan(r.instance); err != nil {
		return cases.TicketNumber{}, err
	}
	held, err := r.cases.About(ctx, key)
	if err != nil {
		return cases.TicketNumber{}, err
	}
	c, err := r.open(ctx, asked, held, time.Unix(request.CreatedAt, 0).UTC())
	if err != nil {
		return cases.TicketNumber{}, err
	}
	if state := c.State(); state == cases.Decided || state == cases.Closed {
		return cases.TicketNumberOf(c.ID), nil
	}
	keep, err := r.keep(ctx, held, key)
	if err != nil {
		return cases.TicketNumber{}, err
	}
	plan, err := plans.Vanish{Case: c, Request: request, Keep: keep}.Plan(r.instance)
	if err != nil {
		return cases.TicketNumber{}, err
	}
	// An acknowledged case refuses the move to decided only once it's decided or closed, as by the same request taken
	// beside this one, and then the request has been carried out.
	if err := r.executor.Run(ctx, plan); err != nil && !errors.Is(err, cases.NotAMove) {
		return cases.TicketNumber{}, err
	}
	return cases.TicketNumberOf(c.ID), nil
}

// open finds the case asked for, or opens it, keeping the registration record of the key it's about first, with the
// cases held about it, as of vanished, as its evidence; and acknowledges it while it's received. It refuses
// (ErrTaken) a case under the ticket number that isn't the one asked for.
func (r *Rights) open(ctx context.Context, asked cases.Case, held []cases.Case, vanished time.Time) (cases.Case,
	error) {
	r.lock.Lock()
	defer r.lock.Unlock()
	number := cases.TicketNumberOf(asked.ID)
	c, found, err := r.cases.Find(ctx, number)
	switch {
	case err != nil:
		return cases.Case{}, err
	case found && (c.ID != asked.ID || c.Kind != asked.Kind || c.Subject != asked.Subject || c.Reason != asked.Reason):
		return cases.Case{}, ErrTaken
	case !found:
		ref, err := r.keepRecord(ctx, asked.Subject.Value, held, vanished)
		if err != nil {
			return cases.Case{}, err
		}
		asked.Evidence = []cases.SealedRef{ref}
		if c, err = r.openRequest(ctx, asked); err != nil {
			return cases.Case{}, err
		}
	}
	return r.acknowledge(ctx, c)
}

// record is a key's registration record, as the sealed store keeps it: one JSON object, {"v", "key", "devices",
// "first", "last", "cases", "vanished"}, its times in seconds since 1970, and a list or a time it doesn't know left
// out.
type record struct {
	V        int      `json:"v"`
	Key      string   `json:"key"`
	Devices  []string `json:"devices,omitempty"`
	First    int64    `json:"first,omitempty"`
	Last     int64    `json:"last,omitempty"`
	Cases    []string `json:"cases,omitempty"`
	Vanished int64    `json:"vanished"`
}

// keepRecord keeps key's registration record, with the cases held about it, as of when it vanished, in the sealed
// store, and returns its reference.
func (r *Rights) keepRecord(ctx context.Context, key string, held []cases.Case, vanished time.Time) (cases.SealedRef,
	error) {
	registration, err := r.registrations.About(ctx, key)
	if err != nil {
		return "", err
	}
	kept := record{V: 1, Key: key, Devices: registration.Devices, First: seconds(registration.First),
		Last: seconds(registration.Last), Vanished: vanished.Unix()}
	for _, c := range aboutKey(held, key) {
		kept.Cases = append(kept.Cases, cases.TicketNumberOf(c.ID).String())
	}
	data, err := json.Marshal(kept)
	if err != nil {
		return "", err
	}
	return r.material.Keep(ctx, RegistrationRecord, data)
}

// kept is what a vanishing of key keeps of the cases held: those about the key, but data-rights requests, that are
// open, and every order, whatever state it stands in. A plan seals all each holds for it before anything goes (keep).
func kept(held []cases.Case, key string) []cases.Case {
	var keep []cases.Case
	for _, c := range aboutKey(held, key) {
		if c.Kind != cases.Rights && (c.State() != cases.Closed || c.Kind == cases.Order) {
			keep = append(keep, c)
		}
	}
	return keep
}

// keep is what a vanishing of key keeps of the cases held, as its plan keeps it (plans.KeptCase): each case kept
// (kept), with what Holdings says it holds beyond its subject, the key's events the hold store holds for it and the
// blobs the case store traces to it, and, for a case about the key itself, every blob the key owns, which it asks for
// once. A case kept about a key is about this one: kept leaves out every case about another (aboutKey).
func (r *Rights) keep(ctx context.Context, held []cases.Case, key string) ([]plans.KeptCase, error) {
	keeping := kept(held, key)
	aboutTheKey := func(c cases.Case) bool { return c.Subject.Type == cases.SubjectKey }
	var owned []string
	if slices.ContainsFunc(keeping, aboutTheKey) {
		var err error
		if owned, err = r.holdings.Owned(ctx, key); err != nil {
			return nil, err
		}
	}
	var keep []plans.KeptCase
	for _, c := range keeping {
		events, err := r.holdings.Held(ctx, c, key)
		if err != nil {
			return nil, err
		}
		blobs, err := r.holdings.Blobs(ctx, c)
		if err != nil {
			return nil, err
		}
		if aboutTheKey(c) {
			blobs = slices.Concat(blobs, owned)
		}
		keep = append(keep, plans.KeptCase{Case: c, Held: events, Blobs: blobs})
	}
	return keep, nil
}

// aboutKey is the cases of held whose subject is key's own: the key, one of its addresses, or an event or a blob,
// which the case store traced to key. A case about another key, or another key's address, that the store traced to
// key too is left out: what it's about isn't key's.
func aboutKey(held []cases.Case, key string) []cases.Case {
	var about []cases.Case
	for _, c := range held {
		subject := c.Subject
		switch subject.Type {
		case cases.SubjectEvent, cases.SubjectBlob:
		case cases.SubjectKey:
			if subject.Value != key {
				continue
			}
		case cases.SubjectAddress:
			if address, err := nostr.ParseAddress(subject.Value); err != nil || address.PubKey != key {
				continue
			}
		default:
			continue
		}
		about = append(about, c)
	}
	return about
}

// seconds is t's seconds since 1970, or 0 for the zero time.
func seconds(t time.Time) int64 {
	if t.IsZero() {
		return 0
	}
	return t.Unix()
}
