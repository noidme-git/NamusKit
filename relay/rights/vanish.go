package rights

import (
	"context"
	"encoding/json"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/plans"
)

// vanishPrefix begins the ID of each case a request to vanish opens, the request's ID after it. IDs that begin
// "rights/" are this package's: the program's intake must refuse a report, or any case from outside, whose ID begins
// so (see Cases), as a request to vanish that names every relay is public, and a reporter who saw it first could
// otherwise take its ticket number here, which Vanish then refuses (ErrTaken) every time.
const vanishPrefix = "rights/vanish/"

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
//  4. It runs the vanishing's plan on the executor, keeping what the cases about the key hold, sealed for each
//     before anything goes: every one that's open, and every order, whatever state it stands in. The plan bans the
//     key's events dated up to the request first, so a copy sent again is refused; then deletes its events and the
//     gift wraps to it dated up to the request, its blobs, what the policy, search and the push relay keep of it;
//     and, last, decides the case.
//
// A request taken again finds its case: a decided one has been carried out, and Vanish does nothing more; any other
// runs its plan again, each step of which changes nothing it has done. A request the plan refuses is plans'
// ErrNotVanish, ErrUnsigned or ErrNotThisRelay, and nothing is opened or kept: taken again, it's refused again. A case
// under the request's ticket number that isn't the request's is ErrTaken. A case the store opened off the request's
// period, on a table Clocks didn't make, is ErrPeriod, and nothing runs; taken again, the request goes on with it.
// Another plans.Error is the instance's, which Options gave; any other error is the stores' or the executor's, and the
// request is to be taken again later.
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
	plan, err := plans.Vanish{Case: c, Request: request, Keep: kept(held, key)}.Plan(r.instance)
	if err != nil {
		return cases.TicketNumber{}, err
	}
	if err := r.executor.Run(ctx, plan); err != nil {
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
// open, and every order, whatever state it stands in. A plan seals what each is about for it before anything goes.
func kept(held []cases.Case, key string) []cases.Case {
	var keep []cases.Case
	for _, c := range aboutKey(held, key) {
		if c.Kind != cases.Rights && (c.State() != cases.Closed || c.Kind == cases.Order) {
			keep = append(keep, c)
		}
	}
	return keep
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
