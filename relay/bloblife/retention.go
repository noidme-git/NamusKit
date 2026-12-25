package bloblife

import (
	"fmt"
	"slices"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
)

// Removal is why a server deletes a blob, as its log counts deletions.
type Removal string

// The reasons a blob is deleted.
const (
	// Orphaned is a blob no live event has ever named, within the policy's OrphanAfter of its last upload.
	Orphaned Removal = "orphaned"
	// Unused is a blob no live event has named for the policy's UnusedAfter, since one last did or, when that came
	// later, since its last upload.
	Unused Removal = "unused"
	// Expired is a blob past the policy's Lifetime, from its first upload.
	Expired Removal = "expired"
	// Unowned is a blob whose owners have all deleted it.
	Unowned Removal = "unowned"
	// TakenDown is a blob a moderator's takedown deletes.
	TakenDown Removal = "taken-down"
)

// Reference returns record named by a live event now, as the server's sweeper finds it among the hashes the relay's
// live events name, which starts its unused clock again. The time never moves back. A record of no blob comes back
// as it is.
func (l *Lifecycle) Reference(record Record) Record {
	if record.none() {
		return record
	}
	record.Referenced = later(record.Referenced, l.now())
	return record
}

// Hold returns record held by ticket, which keeps the blob past every retention clock until the ticket releases
// it: a moderator's tools hold what a case needs. A ticket holds a blob once, however often it asks. It refuses a
// ticket that isn't a ticket's name, as the ban list names one (bans.IsTicket), with an error that wraps ErrInput,
// and record comes back as it was. A record of no blob comes back as it is, as there's nothing to keep.
func (l *Lifecycle) Hold(record Record, ticket string) (Record, error) {
	if !bans.IsTicket(ticket) {
		return record, fmt.Errorf("%w: a ticket that isn't a ticket's name", ErrInput)
	}
	if !record.none() && !slices.Contains(record.Holds, ticket) {
		record.Holds = added(record.Holds, ticket)
	}
	return record, nil
}

// Release returns record no longer held by ticket; one it doesn't hold changes nothing.
func (l *Lifecycle) Release(record Record, ticket string) Record {
	if slices.Contains(record.Holds, ticket) {
		record.Holds = removed(record.Holds, ticket)
	}
	return record
}

// Retain decides whether the server keeps the blob now, by its record: never deleted while it's held (IsHeld);
// otherwise deleted as unowned once no owner is left, and, by the policy's clocks, as expired once its Lifetime has
// passed since its first upload (Stored); as orphaned once OrphanAfter has passed since its last upload
// (LastUploaded) while no live event has ever named it; and, once one has, as unused once UnusedAfter has passed
// since one last did, or since its last upload, when that came later, so an upload, whoever's, never moves a named
// blob onto the orphan clock or deletes it sooner than its unused clock would. Its Effects' Removal says why, and
// Purge drops the blob's copies, or both are empty to keep it, as they are for a record of no blob. The server's
// sweeper asks of each blob, now and then, after it has recorded the references it found.
func (l *Lifecycle) Retain(record Record) Effects {
	if record.none() || record.IsHeld() {
		return Effects{}
	}
	now, named := l.now(), !record.Referenced.IsZero()
	passed := func(after time.Duration, since time.Time) bool {
		return after > 0 && !since.IsZero() && !now.Before(since.Add(after))
	}
	switch {
	case len(record.Owners) == 0:
		return removing(Unowned)
	case passed(l.policy.Lifetime, record.Stored):
		return removing(Expired)
	case !named && passed(l.policy.OrphanAfter, record.LastUploaded):
		return removing(Orphaned)
	case named && passed(l.policy.UnusedAfter, later(record.Referenced, record.LastUploaded)):
		return removing(Unused)
	}
	return Effects{}
}
