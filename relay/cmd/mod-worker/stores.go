package main

import (
	"context"

	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/sealed"
)

// intakeActor is who intake's changes and reads are by, in the case journal and in the sealed store: the worker's
// intake of reports and drafts, as package intake names it.
const intakeActor = "system:intake"

// caseStore is the operator's case journal as intake opens cases in it and finds them (intake.Cases), each change
// by the actor by.
type caseStore struct {
	journal *casejournal.Store
	by      casejournal.Actor
}

// Open opens c in the journal, at its time and on its table, and returns the case as opened.
func (s caseStore) Open(ctx context.Context, c cases.Case) (cases.Case, error) {
	if err := ctx.Err(); err != nil {
		return cases.Case{}, err
	}
	file, err := s.journal.OpenCase(c, s.by)
	if err != nil {
		return cases.Case{}, err
	}
	return file.Case, nil
}

// Find returns the case numbered n, and whether the journal has one.
func (s caseStore) Find(ctx context.Context, n cases.TicketNumber) (cases.Case, bool, error) {
	if err := ctx.Err(); err != nil {
		return cases.Case{}, false, err
	}
	file, found := s.journal.Get(n)
	return file.Case, found, nil
}

// materialStore is the operator's sealed store as intake keeps a case's material in it and reads it back
// (intake.Material), each read by the actor by, for the case it's read for.
type materialStore struct {
	store *sealed.Store
	by    sealed.Actor
}

// Keep seals data as material of kind, for the kind's retention in the instance's schedule, and returns its
// reference.
func (m materialStore) Keep(ctx context.Context, kind string, data []byte) (cases.SealedRef, error) {
	if err := ctx.Err(); err != nil {
		return "", err
	}
	ref, err := m.store.Put(kind, data)
	if err != nil {
		return "", err
	}
	return cases.SealedRef(ref), nil
}

// Read returns the material ref references, read for the case numbered n, which the store's index records as the
// read's reason.
func (m materialStore) Read(ctx context.Context, ref cases.SealedRef, n cases.TicketNumber) ([]byte, error) {
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	return m.store.Get(sealed.Ref(ref), m.by, readReason(n))
}

// readReason is the reason a read of material for the case numbered n gives the sealed store: the case, by its
// ticket number, as the store's index names a read's reason.
func readReason(n cases.TicketNumber) string {
	return "case:" + n.String()
}
