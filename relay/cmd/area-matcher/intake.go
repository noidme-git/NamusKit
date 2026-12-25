package main

import (
	"time"

	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/nip99"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/watch"
	"github.com/noidme-git/NamusKit/relay/watchstore"
)

// resumeJournal keeps the follower's resume point in the matcher's state folder.
const resumeJournal = "follow"

// The outcomes the intake and its alerts count.
const (
	countListings  = "listings.read"
	countMalformed = "listings.malformed"
	countMatches   = "matches"
)

// intakeCountNames are the names of the outcomes the intake and its alerts count.
func intakeCountNames() []string {
	return []string{countListings, countMalformed, countMatches}
}

// alerts is where the intake tells of each listing that matches a watch.
type alerts interface {
	// matched tells of listing l, which matched the watch kept under key at now, and ends at ends, as its event's
	// expiration (NIP-40) says, or never for the zero Time. It runs on the follower's goroutine, one listing at a
	// time.
	matched(now time.Time, key watch.Key, l nip99.Listing, ends time.Time)
}

// countedAlerts are alerts that count each match, an hour at a time.
type countedAlerts struct {
	count func(name string, n int)
}

// matched counts the match.
func (c countedAlerts) matched(time.Time, watch.Key, nip99.Listing, time.Time) {
	c.count(countMatches, 1)
}

// intake hands on each listing the follower reads to the watches it matches.
type intake struct {
	// store keeps the watches.
	store *watchstore.Store
	// alerts are told of each match.
	alerts alerts
	// now is the matcher's clock.
	now func() time.Time
	// count adds n to one of the outcomes intakeCountNames gives.
	count func(name string, n int)
}

// handle reads event as a listing, through package nip99, the reader every part of the relay shares, and tells alerts
// of each watch it matches. A listing nip99 finds malformed, or whose expiration doesn't read, is counted and matches
// none, as it reads differently from what its author meant. handle never fails, so no listing stops the follower.
func (in intake) handle(event nostr.Event) error {
	in.count(countListings, 1)
	listing, err := nip99.Read(event)
	expiration, expires, expirationErr := event.Expiration()
	if err != nil || expirationErr != nil {
		in.count(countMalformed, 1)
		return nil
	}
	var ends time.Time
	if expires {
		ends = time.Unix(expiration, 0)
	}
	now := in.now()
	for _, key := range in.store.Matching(listing) {
		in.alerts.matched(now, key, listing, ends)
	}
	return nil
}

// openResume opens the journal the follower keeps its resume point in, in the state folder dir.
func openResume(dir string, log func(line string)) (*journal.Journal[follow.ResumePoint], error) {
	return journal.Open[follow.ResumePoint](journal.Options{Dir: dir, Name: resumeJournal, Log: log})
}

// newFollower makes the follower of the listings of kinds: it reads those the relay holds from stored, the relay's
// scan, or from live when stored is nil; then those that arrive, from live; and carries on, once started again, from
// the resume point it keeps in points, on clock. Its log names no listing.
func newFollower(live, stored follow.Source, kinds []nostr.Kind, points *journal.Journal[follow.ResumePoint],
	clock follow.Clock, log func(line string)) (*follow.Follower, error) {
	return follow.New(live, nostr.Filter{Kinds: kinds}, follow.Options{Stored: stored, Resume: points, Clock: clock,
		Log: log})
}
