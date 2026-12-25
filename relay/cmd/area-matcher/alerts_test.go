package main

import (
	"context"
	"fmt"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/watch"
)

// quiet is the quiet period of the watches in the alerter's tests: the least time between two alerts of one.
const quiet = 15 * time.Minute

// alertFixture is a matcher from its intake to a fake push relay: the intake hands each listing that matches on to
// an alerter, and each request to delete listings to the removals, which drop what it removes from the alerter's
// counts; the alerter hands each alert straight to a pusher, so a test reads the push relay's requests as soon as the
// call that sends one returns. Its store keeps alice's watch of lamps in tdr1v, put before the matcher started,
// with a quiet period.
type alertFixture struct {
	*pushFixture
	alerter  *alerter
	removals *listingRemovals
	listings intake
}

// newAlertFixture makes an alertFixture whose alerter counts from since: the matcher's start, or where its follower
// resumed.
func newAlertFixture(t *testing.T, since time.Time) *alertFixture {
	t.Helper()
	f := &alertFixture{pushFixture: newPushFixture(t, taken)}
	f.alerter = newAlerter(f.store, since, func() int { return 8 },
		func(a alert) { f.pusher.push(context.Background(), a) }, f.count)
	f.removals = newListingRemovals(newMemory(t), f.alerter, f.count)
	f.listings = intake{store: f.store, alerts: f.alerter, removals: f.removals, now: f.clock.Now, count: f.count}
	f.putBefore(lamps(), "lamps")
	return f
}

// putBefore keeps a watch of topic in tdr1v under key, quiet for the quiet period, as one put before the matcher
// started: the alerter isn't told of it.
func (f *alertFixture) putBefore(key watch.Key, topic string) watch.Watch {
	w := watch.Watch{Cells: []string{"tdr1v"}, Topics: []string{topic}, Kinds: []nostr.Kind{30402},
		QuietPeriod: quiet, Pass: []byte{1}, Expires: f.clock.Now().Add(24 * time.Hour)}
	if err := f.store.Put(key, w); err != nil {
		panic(err)
	}
	return w
}

// put keeps w under key, as the API does when a device puts it, and tells the alerter.
func (f *alertFixture) put(t *testing.T, key watch.Key, w watch.Watch) {
	t.Helper()
	if err := f.store.Put(key, w); err != nil {
		t.Fatal(err)
	}
	f.alerter.put(key, w, f.clock.Now())
}

// read hands each event on to the intake, as the follower does.
func (f *alertFixture) read(t *testing.T, events ...nostr.Event) {
	t.Helper()
	for _, event := range events {
		if err := f.listings.handle(event); err != nil {
			t.Fatal(err)
		}
	}
}

// at moves the clock on to d after the fixture's start.
func (f *alertFixture) at(d time.Duration) {
	f.clock.Advance(time.Unix(testStart, 0).Add(d).Sub(f.clock.Now()))
}

// lamp is bob's listing of a lamp under d, made and published d after the fixture's start, in tdr1v.
func lamp(t *testing.T, d string, at time.Duration) nostr.Event {
	t.Helper()
	return listingAt(t, bob(), d, testStart+int64(at/time.Second), "tdr1v", "lamps")
}

// alerted takes the alerts the push relay has been sent since it was last asked, each as the alert ID of its watch
// and its count, as "lamps:2" for an alert of 2 to alice's watch of lamps.
func (f *alertFixture) alerted(t *testing.T) []string {
	t.Helper()
	names := map[string]string{watch.AlertID("lamps"): "lamps", watch.AlertID("bulbs"): "bulbs"}
	var got []string
	for _, fields := range f.relay.sent() {
		values, _ := fields["values"].(map[string]any)
		id, _ := values["watch"].(string)
		count, _ := values["count"].(float64)
		got = append(got, fmt.Sprintf("%s:%v", names[id], count))
	}
	return got
}

// expectAlerts checks that the push relay was sent the alerts want, in order, since it was last asked.
func (f *alertFixture) expectAlerts(t *testing.T, step string, want ...string) {
	t.Helper()
	if got := f.alerted(t); !slices.Equal(got, want) {
		t.Errorf("%s: the push relay was sent %v, want %v", step, got, want)
	}
}

// TestAWatchHearsOnceEachQuietPeriod: the first listing new to a watch is one request to the push relay at once, an
// alert of one; those that match while the quiet period after it runs are one request at its end, with their count,
// each listing counted once however often it's published meanwhile; a period in which none matched ends with no
// request, and the next listing goes at once.
func TestAWatchHearsOnceEachQuietPeriod(t *testing.T) {
	f := newAlertFixture(t, time.Unix(testStart, 0).Add(-time.Hour))
	f.read(t, lamp(t, "lamp-1", 0))
	f.expectAlerts(t, "the first listing", "lamps:1")

	f.at(time.Minute)
	f.read(t, lamp(t, "lamp-2", time.Minute), lamp(t, "lamp-3", time.Minute))
	f.at(2 * time.Minute)
	f.read(t, lamp(t, "lamp-2", 2*time.Minute))
	f.alerter.due(f.clock.Now())
	f.expectAlerts(t, "while the quiet period runs")

	f.at(quiet)
	f.alerter.due(f.clock.Now())
	f.expectAlerts(t, "at the quiet period's end", "lamps:2")

	f.at(quiet + 5*time.Minute)
	f.read(t, lamp(t, "lamp-4", quiet+5*time.Minute))
	f.at(quiet + 10*time.Minute)
	f.alerter.due(f.clock.Now())
	f.expectAlerts(t, "while the next quiet period runs")
	f.at(2 * quiet)
	f.alerter.due(f.clock.Now())
	f.expectAlerts(t, "at the next quiet period's end", "lamps:1")

	f.at(4 * quiet)
	f.alerter.due(f.clock.Now())
	f.expectAlerts(t, "after a quiet period in which none matched")
	f.read(t, lamp(t, "lamp-5", 4*quiet))
	f.expectAlerts(t, "the next listing", "lamps:1")
	if counted := f.counts(); counted[countAlerts] != 4 || counted[countTaken] != 4 {
		t.Errorf("counted %v, want 4 alerts, each pushed", counted)
	}
}

// TestAWatchCountsFromWhenItWasPut: a watch put before the matcher started counts the listings published after the
// time the alerter counts from, where the follower resumed or the matcher started, as its device saw what its search
// found by then; one put while the matcher runs counts those published after it was put.
func TestAWatchCountsFromWhenItWasPut(t *testing.T) {
	f := newAlertFixture(t, time.Unix(testStart, 0))
	f.read(t, listingAt(t, bob(), "lamp-0", testStart-60, "tdr1v", "lamps"))
	f.expectAlerts(t, "a listing published before the matcher started")
	f.read(t, lamp(t, "lamp-1", time.Minute))
	f.expectAlerts(t, "a listing published after", "lamps:1")

	f.at(10 * time.Minute)
	bulbs := watch.Key{Owner: alice().PublicKey(), ID: "bulbs"}
	w := f.putBefore(bulbs, "bulbs")
	f.put(t, bulbs, w)
	f.at(11 * time.Minute)
	f.read(t, listingAt(t, bob(), "bulb-0", testStart+300, "tdr1v", "bulbs"))
	f.at(12 * time.Minute)
	f.read(t, listingAt(t, bob(), "bulb-1", testStart+720, "tdr1v", "bulbs"))
	f.expectAlerts(t, "a watch put while the matcher runs", "bulbs:1")
	f.at(12*time.Minute + quiet)
	f.alerter.due(f.clock.Now())
	f.expectAlerts(t, "at the quiet period's end, the listing published before the watch was put counted for none")
}

// TestAWatchPutAgainKeepsItsPaceUnlessItsSearchChanged: a watch its device puts again with the same search, as when
// it renews it before its end, keeps its pace and the listings counted; one put again with another search, or
// another quiet period, starts afresh: what was counted for the search before is dropped, and it counts the listings
// published after it was put again.
func TestAWatchPutAgainKeepsItsPaceUnlessItsSearchChanged(t *testing.T) {
	f := newAlertFixture(t, time.Unix(testStart, 0).Add(-time.Hour))
	f.read(t, lamp(t, "lamp-1", 0))
	f.expectAlerts(t, "the first listing", "lamps:1")
	f.at(time.Minute)
	f.read(t, lamp(t, "lamp-2", time.Minute))

	f.at(2 * time.Minute)
	renewed, _, _ := f.store.Get(lamps())
	renewed.Expires = renewed.Expires.Add(24 * time.Hour)
	renewed.Pass = []byte{2}
	f.put(t, lamps(), renewed)
	f.at(quiet)
	f.alerter.due(f.clock.Now())
	f.expectAlerts(t, "a watch renewed", "lamps:1")

	f.at(quiet + time.Minute)
	f.read(t, lamp(t, "lamp-3", quiet+time.Minute))
	f.at(quiet + 2*time.Minute)
	changed := renewed
	changed.Topics = []string{"lamps", "shades"}
	f.put(t, lamps(), changed)
	f.at(2 * quiet)
	f.alerter.due(f.clock.Now())
	f.expectAlerts(t, "a watch put again with another search")
	f.read(t, listingAt(t, bob(), "lamp-4", testStart+int64((quiet+time.Minute)/time.Second), "tdr1v", "lamps"))
	f.expectAlerts(t, "a listing published before the search changed")
	f.read(t, lamp(t, "lamp-5", 2*quiet))
	f.expectAlerts(t, "a listing published after", "lamps:1")

	f.at(2*quiet + time.Minute)
	f.read(t, lamp(t, "lamp-6", 2*quiet+time.Minute))
	slower := changed
	slower.QuietPeriod = 2 * quiet
	f.put(t, lamps(), slower)
	f.at(3 * quiet)
	f.alerter.due(f.clock.Now())
	f.expectAlerts(t, "a watch put again with another quiet period")
}

// TestADroppedWatchHearsNoMore: a watch deleted or ended is dropped, with what was counted for it, so it hears of
// nothing more; put again, it starts afresh.
func TestADroppedWatchHearsNoMore(t *testing.T) {
	f := newAlertFixture(t, time.Unix(testStart, 0).Add(-time.Hour))
	f.read(t, lamp(t, "lamp-1", 0))
	f.expectAlerts(t, "the first listing", "lamps:1")
	f.at(time.Minute)
	f.read(t, lamp(t, "lamp-2", time.Minute))
	w, _, _ := f.store.Get(lamps())
	if err := f.store.Delete(lamps()); err != nil {
		t.Fatal(err)
	}
	f.alerter.drop(lamps())
	f.at(quiet)
	f.alerter.due(f.clock.Now())
	f.expectAlerts(t, "a watch deleted")

	f.at(quiet + time.Minute)
	f.put(t, lamps(), w)
	f.at(quiet + 2*time.Minute)
	f.read(t, lamp(t, "lamp-3", quiet+2*time.Minute))
	f.expectAlerts(t, "the watch put again", "lamps:1")
}

// watchedClock is a manual clock that tells the test of each wait started on it, so the test's Advance never comes
// before the wait it moves on.
type watchedClock struct {
	*testkit.ManualClock
	waits chan time.Duration
}

// After starts the wait, then tells the test of it.
func (c watchedClock) After(d time.Duration) <-chan time.Time {
	fire := c.ManualClock.After(d)
	c.waits <- d
	return fire
}

// TestTheAlerterSendsTheAlertsDueOnItsClock: running, the alerter looks for the alerts due each dueEvery on its clock,
// and sends each.
func TestTheAlerterSendsTheAlertsDueOnItsClock(t *testing.T) {
	f := newAlertFixture(t, time.Unix(testStart, 0).Add(-time.Hour))
	clock := watchedClock{ManualClock: f.clock, waits: make(chan time.Duration, 4)}
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan struct{})
	go func() {
		defer close(done)
		f.alerter.run(ctx, clock)
	}()
	defer func() {
		cancel()
		<-done
	}()
	f.read(t, lamp(t, "lamp-1", 0), lamp(t, "lamp-2", time.Second))
	f.expectAlerts(t, "the first listing", "lamps:1")
	for elapsed := time.Duration(0); elapsed < quiet; elapsed += dueEvery {
		if wait := <-clock.waits; wait != dueEvery {
			t.Fatalf("the alerter waits %v, want %v", wait, dueEvery)
		}
		if got := f.alerted(t); len(got) > 0 {
			t.Fatalf("after %v, the push relay was sent %v, want nothing before the quiet period ends", elapsed, got)
		}
		clock.Advance(dueEvery)
	}
	<-clock.waits
	f.expectAlerts(t, "once the quiet period ended", "lamps:1")
}
