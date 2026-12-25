package main

import (
	"context"
	"errors"
	"slices"

	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/rights"
	"github.com/noidme-git/NamusKit/relay/sealed"
)

// rightsActor is who package rights' changes and reads are by, in the case journal and in the sealed store.
const rightsActor = "system:rights"

// rightsCases is the operator's case journal as package rights opens its cases in it and finds them (rights.Cases),
// each change by rightsActor.
type rightsCases struct {
	journal *casejournal.Store
}

// Open opens c in the journal, at its time and on its table, and returns the case as opened.
func (s rightsCases) Open(ctx context.Context, c cases.Case) (cases.Case, error) {
	return caseStore{journal: s.journal, by: rightsActor}.Open(ctx, c)
}

// Find returns the case numbered n, and whether the journal has one.
func (s rightsCases) Find(ctx context.Context, n cases.TicketNumber) (cases.Case, bool, error) {
	return caseStore{journal: s.journal, by: rightsActor}.Find(ctx, n)
}

// Move moves the case numbered n to the state to, and returns it as it then stands.
func (s rightsCases) Move(ctx context.Context, n cases.TicketNumber, to cases.State) (cases.Case, error) {
	if err := ctx.Err(); err != nil {
		return cases.Case{}, err
	}
	file, err := s.journal.Apply(n, casejournal.Move(to), rightsActor)
	if err != nil {
		return cases.Case{}, err
	}
	return file.Case, nil
}

// About returns every case the journal traces to key among its owners.
func (s rightsCases) About(ctx context.Context, key string) ([]cases.Case, error) {
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	files := s.journal.Query(casejournal.Query{Owner: key})
	found := make([]cases.Case, 0, len(files))
	for _, file := range files {
		found = append(found, file.Case)
	}
	return found, nil
}

// rightsMaterial is the operator's sealed store as package rights keeps material in it and reads it back
// (rights.Material), each read by rightsActor, for the case it's read for.
type rightsMaterial struct {
	store *sealed.Store
}

// Keep seals data as material of kind, for the kind's retention, and returns its reference.
func (m rightsMaterial) Keep(ctx context.Context, kind string, data []byte) (cases.SealedRef, error) {
	return materialStore{store: m.store, by: rightsActor}.Keep(ctx, kind, data)
}

// Read returns the Online material ref references, read for the case numbered about, and whether the store keeps
// it: false for a reference to nothing, or to material shredded.
func (m rightsMaterial) Read(ctx context.Context, ref cases.SealedRef, about cases.TicketNumber) ([]byte, bool,
	error) {
	data, err := materialStore{store: m.store, by: rightsActor}.Read(ctx, ref, about)
	switch {
	case errors.Is(err, sealed.ErrNotFound), errors.Is(err, sealed.ErrShredded):
		return nil, false, nil
	case err != nil:
		return nil, false, err
	}
	return data, true, nil
}

// unrecorded says what the relay registered of a key (rights.Registrations): nothing, as its gate and its write
// policy keep no record on disk of the keys and devices they see, so there's none to give, and a key's export shows
// no registration.
type unrecorded struct{}

// About gives the zero Registration.
func (unrecorded) About(ctx context.Context, _ string) (rights.Registration, error) {
	return rights.Registration{}, ctx.Err()
}

// relayLabels gives the operator's labels about a key (rights.Labels), as the relay stores them: the operator's
// label events, kind 1985, that name the key itself, one of its events, or one of its addresses.
type relayLabels struct {
	stored   follow.Source
	operator string // the operator's key, which signs its labels
}

// labelKind is the kind of a label event (NIP-32).
const labelKind nostr.Kind = 1985

// About reads the key's stored events, for their IDs and addresses, then the operator's stored labels, and returns
// those that name the key, one of those events or one of those addresses, newest first, as the relay gives them.
func (l relayLabels) About(ctx context.Context, key string) ([]nostr.Event, error) {
	ids, addresses := map[string]bool{}, map[string]bool{}
	err := eachStored(ctx, l.stored, nostr.Filter{Authors: []string{key}}, func(event nostr.Event) {
		ids[event.ID] = true
		if at, ok := event.Address(); ok {
			addresses[at.String()] = true
		}
	})
	if err != nil {
		return nil, err
	}
	var labels []nostr.Event
	err = eachStored(ctx, l.stored, nostr.Filter{Kinds: []nostr.Kind{labelKind}, Authors: []string{l.operator}},
		func(label nostr.Event) {
			names := slices.ContainsFunc(label.Tags, func(tag []string) bool {
				if len(tag) < 2 {
					return false
				}
				switch tag[0] {
				case "p":
					return tag[1] == key
				case "e":
					return ids[tag[1]]
				case "a":
					return addresses[tag[1]]
				}
				return false
			})
			if names && !slices.ContainsFunc(labels, func(e nostr.Event) bool { return e.ID == label.ID }) {
				labels = append(labels, label)
			}
		})
	if err != nil {
		return nil, err
	}
	return labels, nil
}

// eachStored hands each event filter matches that source stores to take, as the read gives it.
func eachStored(ctx context.Context, source follow.Source, filter nostr.Filter, take func(nostr.Event)) error {
	read, err := source.Events(ctx, filter, false)
	if err != nil {
		return err
	}
	for event, err := range read {
		if err != nil {
			return err
		}
		if filter.Matches(event) {
			take(event)
		}
	}
	return nil
}

// errNotRead is a record the worker has no way to read yet.
var errNotRead = errors.New("a record the worker has no way to read yet")

// holdings says what the operator's stores hold for a case beyond what its subject names (rights.Holdings): the
// blobs the case journal traces to the case. On an instance that runs the write policy, or the blob server, their
// records, the hold store's and the owners', have no reader the worker can use yet, so their answers fail, and a
// vanishing, which alone asks them, fails with them rather than leaving a key's held events or blobs behind. On one
// that runs neither, nothing is held, and no key owns a blob there.
type holdings struct {
	journal *casejournal.Store
	modules []plans.Module // the modules the instance runs beside its relay and the worker
}

// Held gives none on an instance that runs no write policy, whose hold store would hold them, and fails on one that
// does: the worker has no reader of the hold store yet.
func (h holdings) Held(ctx context.Context, _ cases.Case, _ string) ([]string, error) {
	if !slices.Contains(h.modules, plans.ModulePolicy) {
		return nil, ctx.Err()
	}
	return nil, errNotRead
}

// Blobs returns the blobs the case journal traces to c.
func (h holdings) Blobs(ctx context.Context, c cases.Case) ([]string, error) {
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	file, found := h.journal.Get(cases.TicketNumberOf(c.ID))
	if !found {
		return nil, nil
	}
	return slices.Clone(file.Traces.Blobs), nil
}

// Owned gives none on an instance that runs no blob server, and fails on one that does: the worker has no reader of
// the blob server's owner records yet.
func (h holdings) Owned(ctx context.Context, _ string) ([]string, error) {
	if !slices.Contains(h.modules, plans.ModuleBlob) {
		return nil, ctx.Err()
	}
	return nil, errNotRead
}
