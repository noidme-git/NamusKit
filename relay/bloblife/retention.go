package bloblife

import (
	"fmt"
	"slices"
	"strings"
	"time"
)

// Removal is why a server deletes a blob, as its log counts deletions.
type Removal string

// The reasons a blob is deleted.
const (
	// Orphaned is a blob no live event named within the policy's OrphanAfter of its upload.
	Orphaned Removal = "orphaned"
	// Unused is a blob no live event has named for the policy's UnusedAfter.
	Unused Removal = "unused"
	// Expired is a blob past the policy's Lifetime.
	Expired Removal = "expired"
	// Unowned is a blob whose owners have all deleted it.
	Unowned Removal = "unowned"
	// TakenDown is a blob a moderator's takedown deletes.
	TakenDown Removal = "taken-down"
)

// longestTicket is the longest ticket's name, in bytes, as package bans names a ticket.
const longestTicket = 64

// Reference returns record named by a live event now, as the server's sweeper finds it among the hashes the relay's
// live events name, which starts its unused clock again. The time never moves back.
func (l *Lifecycle) Reference(record Record) Record {
	if now := l.now(); now.After(record.Referenced) {
		record.Referenced = now
	}
	return record
}

// Hold returns record held by ticket, which keeps the blob past every retention clock until the ticket releases
// it: a moderator's tools hold what a case needs. A ticket holds a blob once, however often it asks. It refuses a
// ticket that isn't a ticket's name, as the ban list names one (one to 64 letters, digits, ".", "_" and "-"), with an
// error that wraps ErrInput, and record comes back as it was.
func (l *Lifecycle) Hold(record Record, ticket string) (Record, error) {
	if !isTicket(ticket) {
		return record, fmt.Errorf("%w: a ticket that isn't a ticket's name", ErrInput)
	}
	if at, holds := slices.BinarySearch(record.Holds, ticket); !holds {
		record.Holds = slices.Insert(slices.Clone(record.Holds), at, ticket)
	}
	return record, nil
}

// Release returns record no longer held by ticket; one it doesn't hold changes nothing.
func (l *Lifecycle) Release(record Record, ticket string) Record {
	if at, holds := slices.BinarySearch(record.Holds, ticket); holds {
		record.Holds = slices.Delete(slices.Clone(record.Holds), at, at+1)
	}
	return record
}

// Retain decides whether the server keeps the blob now, by its record: never deleted while it's held (IsHeld);
// otherwise deleted as unowned once no owner is left, and, by the policy's clocks, as expired once its Lifetime has
// passed since its upload, as orphaned once OrphanAfter has passed with no live event naming it, and as unused once
// UnusedAfter has passed since one last did. Its Effects' Removal says why, and Purge drops the blob's copies, or both
// are empty to keep it. The server's sweeper asks of each blob, now and then, after it has recorded the references it
// found.
func (l *Lifecycle) Retain(record Record) Effects {
	if record.IsHeld() {
		return Effects{}
	}
	now := l.now()
	passed := func(after time.Duration, since time.Time) bool {
		return after > 0 && !since.IsZero() && !now.Before(since.Add(after))
	}
	switch {
	case len(record.Owners) == 0:
		return removing(Unowned)
	case passed(l.policy.Lifetime, record.Stored):
		return removing(Expired)
	case record.Referenced.IsZero() && passed(l.policy.OrphanAfter, record.Stored):
		return removing(Orphaned)
	case passed(l.policy.UnusedAfter, record.Referenced):
		return removing(Unused)
	}
	return Effects{}
}

// isTicket reports whether text names a ticket, as package bans names one.
func isTicket(text string) bool {
	const characters = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-"
	return text != "" && len(text) <= longestTicket && strings.Trim(text, characters) == ""
}
