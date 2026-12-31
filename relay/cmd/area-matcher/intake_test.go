package main

import (
	"context"
	"errors"
	"maps"
	"slices"
	"strconv"
	"sync"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/follow/followtest"
	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/nip99"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/relaylink"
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
		Content: "a lamp, barely scratched", Tags: append([][]string{{"d", d}, {"title", "A lamp"},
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
	dir     string // the store's folder
	store   *watchstore.Store
	clock   *testkit.ManualClock
	alerts  *recordedAlerts
	intake  intake
	counted map[string]int
	lock    sync.Mutex
}

func newIntakeFixture(t *testing.T) *intakeFixture {
	t.Helper()
	dir, clock := t.TempDir(), testkit.NewManualClock(time.Unix(testStart, 0))
	store := openStore(t, dir, clock, nil)
	lamps := watch.Watch{Cells: []string{"tdr1v"}, Topics: []string{"lamps"}, Kinds: []nostr.Kind{30402},
		Pass: []byte{1}, Expires: clock.Now().Add(24 * time.Hour)}
	if err := store.Put(watch.Key{Owner: alice().PublicKey(), ID: "lamps"}, lamps); err != nil {
		t.Fatal(err)
	}
	f := &intakeFixture{dir: dir, store: store, clock: clock, alerts: newRecordedAlerts(), counted: map[string]int{}}
	f.intake = intake{store: store, alerts: f.alerts, removals: newListingRemovals(newMemory(t), f.alerts, f.count),
		now: clock.Now, count: f.count}
	return f
}

// openStore opens the store of watches in dir on clock, as the matcher opens it, its journal kept in files, the
// system's when nil, and closes it as the test ends.
func openStore(t *testing.T, dir string, clock *testkit.ManualClock, files journal.Files) *watchstore.Store {
	t.Helper()
	store, err := watchstore.Open(watchstore.Options{Dir: dir, Name: watchesJournal,
		Limits: watchstore.DefaultLimits(), Now: clock.Now, Files: files})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = store.Close() })
	return store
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
// resume point in points, for the watches f's store keeps, on f's clock, into f's intake, until the returned stop is
// called; stop waits for it to return. It returns once the follower is live: it has handed on the listings stored,
// and saved its resume point after them. It fails the test when a read fails first.
func (f *intakeFixture) followListings(t *testing.T, live, stored follow.Source,
	points *journal.Journal[follow.ResumePoint]) (stop func()) {
	t.Helper()
	settled := make(chan follow.State, 1) // the first state past the backfill: live, or reconnecting after a failure
	var once sync.Once
	o := follow.Options{Clock: f.clock, OnState: func(s follow.State) {
		if s == follow.Live || s == follow.Reconnecting {
			once.Do(func() { settled <- s })
		}
	}}
	follower, err := newFollower(relaylink.Link{Live: live, Stored: stored}, []nostr.Kind{30402}, points, f.store, o)
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan error, 1)
	go func() { done <- follower.Run(ctx, f.intake.handle) }()
	stop = func() {
		cancel()
		if err := <-done; !errors.Is(err, context.Canceled) {
			t.Errorf("the follower ended with %v, want its context's end", err)
		}
	}
	select {
	case state := <-settled:
		if state != follow.Live {
			stop()
			t.Fatalf("the follower went %v before it was live: a read failed", state)
		}
	case err := <-done:
		t.Fatalf("the follower ended with %v before it was live", err)
	case <-time.After(10 * time.Second):
		stop()
		t.Fatal("the follower wasn't live in 10 seconds")
	}
	return stop
}

// TestTheMatcherFollowsTheRelaysListings: the matcher reads the listings the relay holds, then those that arrive
// while it runs, and matches each; it reads the requests to delete events beside them, which remove listings.
func TestTheMatcherFollowsTheRelaysListings(t *testing.T) {
	f := newIntakeFixture(t)
	relay := followtest.NewSource()
	relay.Store(listingAt(t, bob(), "lamp-1", testStart-60, "tdr1v", "lamps"))
	stop := f.followListings(t, relay, nil, nil)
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
// journal keeps, rather than all the relay holds, less the follower's margin, the longest quiet period of the watches
// kept and the time an alert due waits for the alerter, so it reads again each listing an alert waited for.
func TestTheMatcherResumesFromItsJournal(t *testing.T) {
	for _, c := range []struct {
		name  string
		quiet time.Duration // the quiet period of bob's watch, kept beside alice's, which has none; zero for no watch
	}{
		{"no watch with a quiet period", 0},
		{"a watch quiet for 15 minutes", 15 * time.Minute},
		{"a watch quiet for a week", 7 * 24 * time.Hour},
	} {
		t.Run(c.name, func(t *testing.T) {
			f := newIntakeFixture(t)
			if c.quiet > 0 {
				bikes := watch.Watch{Cells: []string{"u4pru"}, Topics: []string{"bikes"}, Kinds: []nostr.Kind{30402},
					QuietPeriod: c.quiet, Pass: []byte{2}, Expires: f.clock.Now().Add(30 * 24 * time.Hour)}
				if err := f.store.Put(watch.Key{Owner: bob().PublicKey(), ID: "bikes"}, bikes); err != nil {
					t.Fatal(err)
				}
			}
			state := t.TempDir()
			first := followtest.NewSource()
			first.Store(listingAt(t, bob(), "lamp-1", testStart-60, "tdr1v", "lamps"))
			points, err := openResume(state, nil)
			if err != nil {
				t.Fatal(err)
			}
			stop := f.followListings(t, first, nil, points)
			f.alerts.next(t)
			stop()
			if err := points.Close(); err != nil {
				t.Fatal(err)
			}

			again := followtest.NewSource()
			again.Store(listingAt(t, bob(), "lamp-2", testStart-30, "tdr1v", "lamps"))
			points, err = openResume(state, nil)
			if err != nil {
				t.Fatal(err)
			}
			defer points.Close()
			stop = f.followListings(t, again, nil, points)
			defer stop()
			if got := f.alerts.next(t); got.listing.Identifier != "lamp-2" {
				t.Fatalf("the matcher started again matched %v first, want the listing stored since", got.listing)
			}
			stored := slices.DeleteFunc(again.Requests(), func(r followtest.Request) bool { return r.Live })
			want := testStart - 60 - int64((follow.DefaultMargin+c.quiet+dueEvery)/time.Second)
			if len(stored) == 0 || stored[0].Filter.Since == nil || *stored[0].Filter.Since != want {
				t.Fatalf("the matcher started again read %+v, want its first stored read from %d", stored, want)
			}
		})
	}
}
