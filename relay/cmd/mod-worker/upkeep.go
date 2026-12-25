package main

import (
	"errors"
	"slices"

	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/sealed"
)

// retentionActor is who the case journal's records of shredded material are by: the worker's upkeep, which keeps
// the instance's retention.
const retentionActor = "system:retention"

// keep is a round of upkeep of the worker's stores: the sealed store shreds the material whose retention and holds
// have ended, so nothing is kept longer than the instance says; the case journal records each case whose material
// is then all gone as shredded (casejournal.Shred), so the case names none of it, as the journal leaves to the
// program; and last the journal signs the lines written since its last checkpoint, those records' too, as it asks a
// program that may write nothing for an hour to. A stop between a shredding and its record leaves that case naming
// material that's gone, which each reader takes as gone (sealed.ErrShredded).
func (o *opened) keep() error {
	shredded, sweepErr := o.material.Sweep()
	if err := recordShredded(o.book, o.material, shredded); err != nil {
		return errors.Join(sweepErr, err)
	}
	return errors.Join(sweepErr, o.book.Checkpoint())
}

// recordShredded records in book, as shredded, each case that names some of shredded, the material a sweep of
// material has just shredded, once all the material it names is gone: what it names beside, which a legal hold may
// have kept longer, it asks material's trail about.
func recordShredded(book *casejournal.Store, material *sealed.Store, shredded []sealed.Ref) error {
	if len(shredded) == 0 {
		return nil
	}
	gone := map[cases.SealedRef]bool{}
	for _, ref := range shredded {
		gone[cases.SealedRef(ref)] = true
	}
	isGone := func(ref cases.SealedRef) bool { return gone[ref] }
	for _, file := range book.Query(casejournal.Query{}) {
		named := materialOf(file.Case)
		if !file.Shredded.IsZero() || !slices.ContainsFunc(named, isGone) {
			continue
		}
		allGone, err := allShredded(material, named, gone)
		if err != nil {
			return err
		}
		if !allGone {
			continue
		}
		if _, err := book.Apply(file.Number, casejournal.Shred(), retentionActor); err != nil &&
			!errors.Is(err, casejournal.ErrShredded) {
			return err
		}
	}
	return nil
}

// materialOf is the material c names in the sealed store: its evidence, and its reporter's contact.
func materialOf(c cases.Case) []cases.SealedRef {
	named := slices.Clone(c.Evidence)
	if c.Reporter != "" {
		named = append(named, c.Reporter)
	}
	return named
}

// allShredded reports whether material has shredded each of named, or holds nothing by it: those in gone, which a
// sweep has just shredded, and each other one as its trail says.
func allShredded(material *sealed.Store, named []cases.SealedRef, gone map[cases.SealedRef]bool) (bool, error) {
	for _, ref := range named {
		if gone[ref] {
			continue
		}
		trail, err := material.Trail(sealed.Ref(ref))
		switch {
		case errors.Is(err, sealed.ErrNotFound):
			continue
		case err != nil:
			return false, err
		case len(trail) == 0 || trail[len(trail)-1].Op != sealed.OpShred:
			return false, nil
		}
	}
	return true, nil
}
