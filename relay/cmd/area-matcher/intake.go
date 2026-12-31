package main

import (
	"slices"
	"time"

	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/nip99"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/relaylink"
	"github.com/noidme-git/NamusKit/relay/removals"
	"github.com/noidme-git/NamusKit/relay/watch"
	"github.com/noidme-git/NamusKit/relay/watchstore"
)

// resumeJournal keeps the follower's resume point in the matcher's state folder.
const resumeJournal = "follow"

// The outcomes the intake counts.
const (
	countListings  = "listings.read"
	countMalformed = "listings.malformed"
	countMatches   = "matches"
)

// intakeCountNames are the names of the outcomes the intake counts.
func intakeCountNames() []string {
	return []string{countListings, countMalformed, countMatches}
}

// alerts is where the intake tells of each listing that matches a watch, and the removals of each listing removed.
type alerts interface {
	// matched tells of listing l, in version v, which matched the watch kept under key at now. It runs on the
	// follower's goroutine, one listing at a time.
	matched(now time.Time, key watch.Key, l nip99.Listing, v watch.Version)
	// removed tells of the listings removed, which drop reports, given a listing's address and the version of it
	// counted: none of them alerts.
	removed(drop func(listing nostr.Address, v watch.Version) bool)
}

// intake hands on each listing the follower reads to the watches it matches, and each request to delete listings to
// the removals.
type intake struct {
	// store keeps the watches.
	store *watchstore.Store
	// alerts are told of each match.
	alerts alerts
	// removals keep the listings removed out of the alerts.
	removals *listingRemovals
	// now is the matcher's clock.
	now func() time.Time
	// count adds n to one of the outcomes intakeCountNames gives.
	count func(name string, n int)
}

// handle hands a request to delete events (NIP-09) on to the removals; and reads any other event as a listing, through
// package nip99, the reader every part of the relay shares, and tells alerts of each watch it matches, with the
// version the event gives: its ID, when it was made, and when the listing ends, as its expiration (NIP-40) says. A
// listing a removal removed is kept out. A listing nip99 finds malformed, or whose expiration doesn't read, is
// counted and matches none, as it reads differently from what its author meant. handle never fails, so no event
// stops the follower.
func (in intake) handle(event nostr.Event) error {
	if event.Kind == removals.DeletionKind {
		in.removals.delete(event)
		return nil
	}
	in.count(countListings, 1)
	listing, err := nip99.Read(event)
	expiration, expires, expirationErr := event.Expiration()
	if err != nil || expirationErr != nil {
		in.count(countMalformed, 1)
		return nil
	}
	version := watch.Version{ID: event.ID, CreatedAt: time.Unix(event.CreatedAt, 0)}
	if expires {
		version.Ends = time.Unix(expiration, 0)
	}
	in.removals.admit(event, func() {
		now := in.now()
		keys := in.store.Matching(listing)
		in.count(countMatches, len(keys))
		for _, key := range keys {
			in.alerts.matched(now, key, listing, version)
		}
	})
	return nil
}

// openResume opens the journal the follower keeps its resume point in, in the state folder dir.
func openResume(dir string, log func(line string)) (*journal.Journal[follow.ResumePoint], error) {
	return journal.Open[follow.ResumePoint](journal.Options{Dir: dir, Name: resumeJournal, Log: log})
}

// newFollower makes the follower of the listings of kinds, and of the requests to delete events (NIP-09), which
// remove them, on relay, with options o, of which it keeps the caller's clock, log and states told: it reads those the
// relay holds from its stored source, its scan, or from its socket when it has none; then those that arrive, from its
// socket; and carries on, once started again, from the resume point it keeps in points. Its log names no listing.
//
// Started again, it reads from its resume point less a margin: the follower's own (follow.DefaultMargin), for the
// events the relay lets be dated behind their arrival, and the longest quiet period of the watches kept, with the
// time an alert due can wait for the alerter (dueEvery). So it reads again every listing an alert waited for as the
// matcher stopped, which arrived within that quiet period, for the watch's throttle to count it again.
func newFollower(relay relaylink.Link, kinds []nostr.Kind, points *journal.Journal[follow.ResumePoint],
	watches *watchstore.Store, o follow.Options) (*follow.Follower, error) {
	read := append(slices.Clone(kinds), removals.DeletionKind)
	o.Resume = points
	o.Margin = follow.DefaultMargin + watches.LongestQuietPeriod() + dueEvery
	return relay.Follower(nostr.Filter{Kinds: read}, o)
}
