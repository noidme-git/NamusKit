package main

import (
	"context"
	"errors"
	"maps"
	"slices"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/follow/followtest"
	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/nip99"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/removals"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/watch"
	"github.com/noidme-git/NamusKit/relay/watchstore"
)

// listingAt is a classified listing signer publishes at createdAt, under the d tag d, filed in cell, with topic, and
// published_at its created_at; tags adds tags.
func listingAt(t *testing.T, signer nostrtest.Signer, d string, createdAt int64, cell, topic string,
	tags ...[]string) nostr.Event {
	t.Helper()
	event, err := signer.Sign(context.Background(), nostr.Event{CreatedAt: createdAt, Kind: 30402,
		Content: "a lamp, hardly used", Tags: append([][]string{{"d", d}, {"title", "A lamp"},
			{"published_at", strconv.FormatInt(createdAt, 10)}, {"g", cell}, {"t", topic}}, tags...)})
	if err != nil {
		t.Fatal(err)
	}
	return event
}

// match is one match the intake told of.
type match struct {
	key     watch.Key
	listing nostr.Address
	version watch.Version
}

// recordedAlerts records the matches the intake tells of, and hands each on to a channel the test reads.
type recordedAlerts struct {
	lock    sync.Mutex
	matches []match
	told    chan match
}

func newRecordedAlerts() *recordedAlerts {
	return &recordedAlerts{told: make(chan match, 1024)}
}

// removed takes the removals of listings, which the tests of the intake don't read.
func (r *recordedAlerts) removed(func(nostr.Address, watch.Version) bool) {}

func (r *recordedAlerts) matched(_ time.Time, key watch.Key, l nip99.Listing, v watch.Version) {
	r.lock.Lock()
	defer r.lock.Unlock()
	m := match{key: key, listing: l.Address, version: v}
	r.matches = append(r.matches, m)
	r.told <- m
}

// next waits for the next match the intake tells of.
func (r *recordedAlerts) next(t *testing.T) match {
	t.Helper()
	select {
	case m := <-r.told:
		return m
	case <-time.After(10 * time.Second):
		t.Fatal("no match came")
		return match{}
	}
}

// intakeFixture is a store with one watch, alice's, of lamps in the cell tdr1v, and an intake into it whose matches
// a recordedAlerts takes.
type intakeFixture struct {
	store   *watchstore.Store
	clock   *testkit.ManualClock
	alerts  *recordedAlerts
	intake  intake
	counted map[string]int
	lock    sync.Mutex
}

func newIntakeFixture(t *testing.T) *intakeFixture {
	t.Helper()
	clock := testkit.NewManualClock(time.Unix(testStart, 0))
	store, err := watchstore.Open(watchstore.Options{Dir: t.TempDir(), Name: watchesJournal,
		Limits: watchstore.DefaultLimits(), Now: clock.Now})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = store.Close() })
	lamps := watch.Watch{Cells: []string{"tdr1v"}, Topics: []string{"lamps"}, Kinds: []nostr.Kind{30402},
		Pass: []byte{1}, Expires: clock.Now().Add(24 * time.Hour)}
	if err := store.Put(watch.Key{Owner: alice().PublicKey(), ID: "lamps"}, lamps); err != nil {
		t.Fatal(err)
	}
	f := &intakeFixture{store: store, clock: clock, alerts: newRecordedAlerts(), counted: map[string]int{}}
	f.intake = intake{store: store, alerts: f.alerts, removals: newListingRemovals(newMemory(t), f.alerts, f.count),
		now: clock.Now, count: f.count}
	return f
}

// newMemory makes the memory of the listings' removals, as the matcher makes it.
func newMemory(t *testing.T) *removals.Memory {
	t.Helper()
	memory, err := removals.New(removals.Options{Kinds: []nostr.Kind{30402}})
	if err != nil {
		t.Fatal(err)
	}
	return memory
}

// count adds n to the outcome name, as the matcher's hourly count does.
func (f *intakeFixture) count(name string, n int) {
	f.lock.Lock()
	defer f.lock.Unlock()
	f.counted[name] += n
}

// counts are the outcomes counted so far, those counted zero times left out.
func (f *intakeFixture) counts() map[string]int {
	f.lock.Lock()
	defer f.lock.Unlock()
	return maps.Clone(f.counted)
}

// TestTheIntakeTellsOfEachWatchAListingMatches: a listing is told of to each watch it matches, in the version its
// event gives, its ID, when it was made, and when it ends as its expiration says; one that matches none is told of to
// none; and one package nip99 finds malformed, or whose expiration doesn't read, is counted, and matches none.
func TestTheIntakeTellsOfEachWatchAListingMatches(t *testing.T) {
	f := newIntakeFixture(t)
	key := watch.Key{Owner: alice().PublicKey(), ID: "lamps"}
	ends := testStart + 3600
	events := []nostr.Event{
		listingAt(t, bob(), "lamp-1", testStart, "tdr1v", "lamps", []string{"expiration", strconv.Itoa(ends)}),
		listingAt(t, bob(), "lamp-2", testStart, "u4pru", "lamps"),
		listingAt(t, bob(), "lamp-3", testStart, "tdr1v", "lamps", []string{"g", "TDR1V"}),
		listingAt(t, bob(), "lamp-4", testStart, "tdr1v", "lamps", []string{"expiration", "soon"}),
		listingAt(t, bob(), "lamp-5", testStart, "tdr1v", "lamps"),
	}
	for _, event := range events {
		if err := f.intake.handle(event); err != nil {
			t.Fatalf("handle: %v", err)
		}
	}
	bobs := func(d string) nostr.Address {
		return nostr.Address{Kind: 30402, PubKey: bob().PublicKey(), Identifier: d}
	}
	made := time.Unix(testStart, 0)
	want := []match{
		{key: key, listing: bobs("lamp-1"),
			version: watch.Version{ID: events[0].ID, CreatedAt: made, Ends: time.Unix(int64(ends), 0)}},
		{key: key, listing: bobs("lamp-5"), version: watch.Version{ID: events[4].ID, CreatedAt: made}},
	}
	if !slices.Equal(f.alerts.matches, want) {
		t.Errorf("the intake told of %+v, want %+v", f.alerts.matches, want)
	}
	if counted := f.counts(); counted[countListings] != 5 || counted[countMalformed] != 2 ||
		counted[countMatches] != 2 {
		t.Errorf("counted %v, want 5 listings read, 2 malformed and 2 matches", counted)
	}
}

// followListings runs a follower of the listings, made as the matcher makes it, from live and stored, keeping its
// resume point in points, into f's intake, until the returned stop is called; stop waits for it to return.
func (f *intakeFixture) followListings(t *testing.T, live, stored follow.Source,
	points *journal.Journal[follow.ResumePoint], log func(string)) (stop func()) {
	t.Helper()
	follower, err := newFollower(live, stored, []nostr.Kind{30402}, points, f.clock, log)
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan error, 1)
	go func() { done <- follower.Run(ctx, f.intake.handle) }()
	return func() {
		cancel()
		if err := <-done; !errors.Is(err, context.Canceled) {
			t.Errorf("the follower ended with %v, want its context's end", err)
		}
	}
}

// TestTheMatcherFollowsTheRelaysListings: the matcher reads the listings the relay holds, then those that arrive
// while it runs, and matches each; it reads the requests to delete events beside them, which remove listings.
func TestTheMatcherFollowsTheRelaysListings(t *testing.T) {
	f := newIntakeFixture(t)
	relay := followtest.NewSource()
	relay.Store(listingAt(t, bob(), "lamp-1", testStart-60, "tdr1v", "lamps"))
	stop := f.followListings(t, relay, nil, nil, nil)
	defer stop()
	if got := f.alerts.next(t); got.listing.Identifier != "lamp-1" {
		t.Fatalf("the first match is of %v, want the listing the relay held", got.listing)
	}
	relay.Publish(listingAt(t, carol(), "lamp-2", testStart, "tdr1v", "lamps"))
	if got := f.alerts.next(t); got.listing.Identifier != "lamp-2" || got.listing.PubKey != carol().PublicKey() {
		t.Fatalf("the next match is of %v, want the listing that arrived", got.listing)
	}
	for _, request := range relay.Requests() {
		if !slices.Equal(request.Filter.Kinds, []nostr.Kind{30402, 5}) {
			t.Errorf("the follower read %+v, want the listings' kinds and the deletions'", request.Filter)
		}
	}
}

// TestTheMatcherResumesFromItsJournal: a matcher started again reads the listings stored from the resume point its
// journal keeps, less the follower's margin, rather than all the relay holds.
func TestTheMatcherResumesFromItsJournal(t *testing.T) {
	f := newIntakeFixture(t)
	state := t.TempDir()
	first := followtest.NewSource()
	first.Store(listingAt(t, bob(), "lamp-1", testStart-60, "tdr1v", "lamps"))
	points, err := openResume(state, nil)
	if err != nil {
		t.Fatal(err)
	}
	stop := f.followListings(t, first, nil, points, nil)
	f.alerts.next(t)
	stop()
	if err := points.Close(); err != nil {
		t.Fatal(err)
	}

	again := followtest.NewSource()
	points, err = openResume(state, nil)
	if err != nil {
		t.Fatal(err)
	}
	defer points.Close()
	logged := make(chan string, 16)
	stop = f.followListings(t, again, nil, points, logTo(logged))
	defer stop()
	waitForLine(t, logged, "follow: backfilled")
	stored := slices.DeleteFunc(again.Requests(), func(r followtest.Request) bool { return r.Live })
	want := testStart - 60 - int64(follow.DefaultMargin/time.Second)
	if len(stored) == 0 || stored[0].Filter.Since == nil || *stored[0].Filter.Since != want {
		t.Fatalf("the matcher started again read %+v, want its first stored read from %d", stored, want)
	}
}

// waitForLine waits for a line logged that starts with prefix.
func waitForLine(t *testing.T, logged <-chan string, prefix string) string {
	t.Helper()
	for {
		select {
		case line := <-logged:
			if strings.HasPrefix(line, prefix) {
				return line
			}
		case <-time.After(10 * time.Second):
			t.Fatalf("nothing logged starts with %q", prefix)
			return ""
		}
	}
}

// logTo is a log that hands each line on to logged, and drops it when logged is full, so a log never holds up the
// follower that writes it.
func logTo(logged chan<- string) func(line string) {
	return func(line string) {
		select {
		case logged <- line:
		default:
		}
	}
}
