package main

import (
	"cmp"
	"context"
	"errors"
	"fmt"
	"io/fs"
	"maps"
	"slices"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/nip99"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/watch"
)

// quiet is the quiet period of the watches in the alerter's tests: the least time between two alerts of one.
const quiet = 15 * time.Minute

// alertStart is when the alerter's tests begin, in seconds since 1970 began: an hour after alice put her watch of
// lamps, at testStart.
const alertStart = testStart + 3600

// alertFixture is a matcher from its intake to a fake push relay: the intake hands each listing that matches on to
// an alerter, and each request to delete listings to the removals, which drop what it removes from the alerter's
// counts; the alerter hands each alert straight to a pusher, so a test reads the push relay's requests as soon as the
// call that sends one returns. Its store keeps alice's watch of lamps in tdr1v, with a quiet period, put an hour
// before the test begins, at alertStart.
type alertFixture struct {
	*pushFixture
	alerter  *alerter
	removals *listingRemovals
	listings intake
}

func newAlertFixture(t *testing.T) *alertFixture {
	t.Helper()
	f := &alertFixture{pushFixture: newPushFixture(t, taken)}
	f.put(t, lamps(), f.watchOf("lamps"))
	f.clock.Advance(time.Unix(alertStart, 0).Sub(f.clock.Now()))
	f.start(t)
	return f
}

// start makes the matcher's alerter, its removals and its intake over the fixture's store, as the matcher makes them
// as it starts.
func (f *alertFixture) start(t *testing.T) {
	t.Helper()
	f.alerter = newAlerter(f.store, func() int { return 8 }, func(a alert) { f.pusher.push(context.Background(), a) },
		f.count)
	f.removals = newListingRemovals(newMemory(t), f.alerter, f.count)
	f.listings = intake{store: f.store, alerts: f.alerter, removals: f.removals, now: f.clock.Now, count: f.count}
}

// restart starts the matcher again, its store's journal kept in files, the system's when nil: it closes the store,
// opens it again from its folder, and makes the matcher's parts again over it, so nothing they kept in memory is
// left.
func (f *alertFixture) restart(t *testing.T, files journal.Files) {
	t.Helper()
	if err := f.store.Close(); err != nil {
		t.Fatal(err)
	}
	f.store = openStore(t, f.dir, f.clock, files)
	f.pusher = f.newPusher()
	f.start(t)
}

// watchOf is alice's watch of topic in tdr1v, quiet for the quiet period, which ends a day after the clock's now.
func (f *alertFixture) watchOf(topic string) watch.Watch {
	return watch.Watch{Cells: []string{"tdr1v"}, Topics: []string{topic}, Kinds: []nostr.Kind{30402},
		QuietPeriod: quiet, Pass: []byte{1}, Expires: f.clock.Now().Add(24 * time.Hour)}
}

// put keeps w under key, as the API does when a device puts it.
func (f *alertFixture) put(t *testing.T, key watch.Key, w watch.Watch) {
	t.Helper()
	if err := f.store.Put(key, w); err != nil {
		t.Fatal(err)
	}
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

// at moves the clock on to d after alertStart.
func (f *alertFixture) at(d time.Duration) {
	f.clock.Advance(time.Unix(alertStart, 0).Add(d).Sub(f.clock.Now()))
}

// lamp is bob's listing of a lamp under d, made and published at after alertStart, in tdr1v.
func lamp(t *testing.T, d string, at time.Duration) nostr.Event {
	t.Helper()
	return listingAt(t, bob(), d, alertStart+int64(at/time.Second), "tdr1v", "lamps")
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
	f := newAlertFixture(t)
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

// TestAWatchCountsFromWhenItWasPut: a watch counts the listings published after it was put, as its device saw what
// its search found by then, whether it was put before the matcher started or while it runs.
func TestAWatchCountsFromWhenItWasPut(t *testing.T) {
	f := newAlertFixture(t)
	f.read(t, listingAt(t, bob(), "lamp-0", testStart-60, "tdr1v", "lamps"))
	f.expectAlerts(t, "a listing published before the watch was put")
	f.read(t, lamp(t, "lamp-1", time.Minute))
	f.expectAlerts(t, "a listing published after", "lamps:1")

	f.at(10 * time.Minute)
	bulbs := watch.Key{Owner: alice().PublicKey(), ID: "bulbs"}
	f.put(t, bulbs, f.watchOf("bulbs"))
	f.at(11 * time.Minute)
	f.read(t, listingAt(t, bob(), "bulb-0", alertStart+300, "tdr1v", "bulbs"))
	f.at(12 * time.Minute)
	f.read(t, listingAt(t, bob(), "bulb-1", alertStart+720, "tdr1v", "bulbs"))
	f.expectAlerts(t, "a watch put while the matcher runs", "bulbs:1")
	f.at(12*time.Minute + quiet)
	f.alerter.due(f.clock.Now())
	f.expectAlerts(t, "at the quiet period's end, the listing published before the watch was put counted for none")
}

// TestAWatchPutAgainKeepsItsPaceUnlessItsSearchChanged: a watch its device puts again with the same search, as when
// it renews it before its end, keeps its pace and the listings counted; one put again with another search, or
// another quiet period, starts afresh, whether a listing matches before its alert was due or not: what was counted
// for the search before is dropped, and it counts the listings published after it was put again, the first of them
// sent at once.
func TestAWatchPutAgainKeepsItsPaceUnlessItsSearchChanged(t *testing.T) {
	f := newAlertFixture(t)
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
	f.read(t, lamp(t, "lamp-4", quiet+time.Minute))
	f.expectAlerts(t, "a listing published before the search changed")
	f.read(t, lamp(t, "lamp-5", 2*quiet))
	f.expectAlerts(t, "a listing published after", "lamps:1")

	f.at(2*quiet + time.Minute)
	f.read(t, lamp(t, "lamp-6", 2*quiet+time.Minute))
	slower := changed
	slower.QuietPeriod = 2 * quiet
	f.put(t, lamps(), slower)
	f.at(2*quiet + 2*time.Minute)
	f.read(t, lamp(t, "lamp-7", 2*quiet+2*time.Minute))
	f.expectAlerts(t, "a listing published after the quiet period changed", "lamps:1")
	f.at(3 * quiet)
	f.alerter.due(f.clock.Now())
	f.expectAlerts(t, "a watch put again with another quiet period")
}

// listed is bob's listing of a lamp under d, made and published at after alertStart, in tdr1v.
type listed struct {
	d  string
	at time.Duration
}

// TestAWatchCarriesOnOnceTheMatcherStartsAgain: the matcher started again carries each watch on as the store keeps
// its pace. An alert that waited for its quiet period's end when the matcher stopped goes at that end, with the
// listings counted before the stop, which the follower reads again, and none goes before; one whose end came as the
// matcher stopped goes as the follower reads its listings again. A watch whose quiet period ran sends the next new
// listing at once; one never alerted counts from when it was put. One its device renews before its first match since
// the start keeps its pace; one put again with another search starts afresh.
func TestAWatchCarriesOnOnceTheMatcherStartsAgain(t *testing.T) {
	type step struct {
		at      time.Duration // when the step comes, after alertStart
		restart bool          // whether the matcher starts again first
		put     string        // "renew" or "search": alice's device puts the watch again, renewed or with another search
		read    []listed      // the listings the follower reads, after the restart and the put
		want    []string      // the alerts sent by the step's end, those due then among them
	}
	for _, c := range []struct {
		name  string
		steps []step
	}{
		{"an alert that waited goes at its quiet period's end, with the listings counted before the restart", []step{
			{at: 0, read: []listed{{"lamp-1", 0}}, want: []string{"lamps:1"}},
			{at: time.Minute, read: []listed{{"lamp-2", time.Minute}}},
			{at: 5 * time.Minute, restart: true, read: []listed{{"lamp-2", time.Minute}, {"lamp-1", 0}}},
			{at: 6 * time.Minute, read: []listed{{"lamp-3", 6 * time.Minute}}},
			{at: quiet - time.Second},
			{at: quiet, want: []string{"lamps:2"}},
		}},
		{"an alert due as the matcher stopped goes as its listings are read again", []step{
			{at: 0, read: []listed{{"lamp-1", 0}}, want: []string{"lamps:1"}},
			{at: time.Minute, read: []listed{{"lamp-2", time.Minute}}},
			{at: quiet + time.Second, restart: true, read: []listed{{"lamp-2", time.Minute}, {"lamp-1", 0}},
				want: []string{"lamps:1"}},
		}},
		{"a watch whose quiet period ran sends the next new listing at once", []step{
			{at: 0, read: []listed{{"lamp-1", 0}}, want: []string{"lamps:1"}},
			{at: quiet + 5*time.Minute, restart: true, read: []listed{{"lamp-1", 0}}},
			{at: quiet + 6*time.Minute, read: []listed{{"lamp-2", quiet + 6*time.Minute}}, want: []string{"lamps:1"}},
		}},
		{"a watch never alerted counts from when it was put", []step{
			{at: 0, restart: true, read: []listed{{"lamp-0", -2 * time.Hour}}},
			{at: time.Minute, read: []listed{{"lamp-1", -30 * time.Minute}}, want: []string{"lamps:1"}},
		}},
		{"a watch renewed before its first match since the restart keeps its pace", []step{
			{at: 0, read: []listed{{"lamp-1", 0}}, want: []string{"lamps:1"}},
			{at: time.Minute, read: []listed{{"lamp-2", time.Minute}}},
			{at: 5 * time.Minute, restart: true, put: "renew", read: []listed{{"lamp-2", time.Minute}, {"lamp-1", 0}}},
			{at: quiet - time.Second},
			{at: quiet, want: []string{"lamps:1"}},
		}},
		{"a watch put again with another search since the restart starts afresh", []step{
			{at: 0, read: []listed{{"lamp-1", 0}}, want: []string{"lamps:1"}},
			{at: time.Minute, read: []listed{{"lamp-2", time.Minute}}},
			{at: 5 * time.Minute, restart: true, put: "search", read: []listed{{"lamp-2", time.Minute}, {"lamp-1", 0}}},
			{at: quiet},
			{at: quiet + time.Minute, read: []listed{{"lamp-3", quiet + time.Minute}}, want: []string{"lamps:1"}},
		}},
	} {
		t.Run(c.name, func(t *testing.T) {
			f := newAlertFixture(t)
			for _, s := range c.steps {
				f.at(s.at)
				if s.restart {
					f.restart(t, nil)
				}
				if s.put != "" {
					w, _, _ := f.store.Get(lamps())
					w.Pass, w.Expires = []byte{2}, w.Expires.Add(24*time.Hour)
					if s.put == "search" {
						w.Topics = []string{"lamps", "shades"}
					}
					f.put(t, lamps(), w)
				}
				for _, l := range s.read {
					f.read(t, lamp(t, l.d, l.at))
				}
				f.alerter.due(f.clock.Now())
				f.expectAlerts(t, fmt.Sprintf("at %v", s.at), s.want...)
			}
		})
	}
}

// errDiskFull is the failure of a write to a fullDisk.
var errDiskFull = errors.New("no space left on the disk")

// fullDisk is the system's files, as a disk that fills when full is set: from then, until it's cleared, every write to
// a file fails.
type fullDisk struct {
	journal.Files
	full atomic.Bool
}

func (d *fullDisk) OpenFile(path string, flag int, mode fs.FileMode) (journal.File, error) {
	file, err := d.Files.OpenFile(path, flag, mode)
	if err != nil {
		return nil, err
	}
	return fullFile{File: file, full: &d.full}, nil
}

// fullFile is a file on a fullDisk.
type fullFile struct {
	journal.File
	full *atomic.Bool
}

func (f fullFile) Write(b []byte) (int, error) {
	if f.full.Load() {
		return 0, errDiskFull
	}
	return f.File.Write(b)
}

// TestAnAlertTheStoreCantRecordStillGoes: an alert whose time the store can't keep, as its disk is full, still goes,
// and is counted; the watch's pace stays as it was, so once the matcher starts again, its throttle counts the
// listings of that alert again, and sends them again, rather than never.
func TestAnAlertTheStoreCantRecordStillGoes(t *testing.T) {
	f := newAlertFixture(t)
	disk := &fullDisk{Files: journal.SystemFiles()}
	f.restart(t, disk)
	disk.full.Store(true)
	f.read(t, lamp(t, "lamp-1", 0))
	f.expectAlerts(t, "the listing, on a full disk", "lamps:1")
	if counted := f.counts(); counted[countAlerts] != 1 || counted[countUnrecorded] != 1 {
		t.Errorf("counted %v, want 1 alert, unrecorded", counted)
	}
	if _, pace, _ := f.store.Get(lamps()); !pace.Last.IsZero() {
		t.Errorf("the store keeps the watch's last alert at %v, want none", pace.Last)
	}

	disk.full.Store(false)
	f.at(time.Minute)
	f.restart(t, disk)
	f.read(t, lamp(t, "lamp-1", 0))
	f.expectAlerts(t, "the listing read again once the matcher started again", "lamps:1")
	if _, pace, _ := f.store.Get(lamps()); !pace.Last.Equal(f.clock.Now()) {
		t.Errorf("the store keeps the watch's last alert at %v, want %v", pace.Last, f.clock.Now())
	}
}

// TestAnAlertWhoseWatchWentMeanwhileRecordsNothing: an alert whose watch its device deleted while it went has no pace
// to record, which isn't counted as an alert the store couldn't record.
func TestAnAlertWhoseWatchWentMeanwhileRecordsNothing(t *testing.T) {
	f := newAlertFixture(t)
	f.alerter.send = func(a alert) {
		if err := f.store.Delete(a.key); err != nil {
			t.Error(err)
		}
	}
	f.read(t, lamp(t, "lamp-1", 0))
	if counted := f.counts(); counted[countAlerts] != 1 || counted[countUnrecorded] != 0 {
		t.Errorf("counted %v, want 1 alert, none unrecorded", counted)
	}
}

// TestADroppedWatchHearsNoMore: a watch deleted or ended is dropped, with what was counted for it, so it hears of
// nothing more; put again, it starts afresh.
func TestADroppedWatchHearsNoMore(t *testing.T) {
	f := newAlertFixture(t)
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

// TestTheAlerterKeepsThrottlesOnlyOfTheStoresWatches: the alerter keeps a watch's throttle only while its store
// keeps the watch. It forgets the throttle of each watch it's told the store let go, deleted at its device's request
// or ended, and makes none for a watch matched once the store has let it go; so it never keeps more throttles than
// the store keeps watches.
func TestTheAlerterKeepsThrottlesOnlyOfTheStoresWatches(t *testing.T) {
	f := newAlertFixture(t)
	deleted := watch.Key{Owner: alice().PublicKey(), ID: "lamps-deleted"}
	f.put(t, deleted, f.watchOf("lamps"))
	ending := watch.Key{Owner: alice().PublicKey(), ID: "lamps-ending"}
	short := f.watchOf("lamps")
	short.Expires = f.clock.Now().Add(time.Hour)
	f.put(t, ending, short)
	f.read(t, lamp(t, "lamp-1", 0))
	f.expectThrottles(t, "three watches matched", lamps(), deleted, ending)

	if err := f.store.Delete(deleted); err != nil {
		t.Fatal(err)
	}
	f.alerter.drop(deleted) // as the API tells it of a watch its device deleted
	f.at(2 * time.Hour)
	f.alerter.drop(f.store.Expire()...) // as the matcher's expiry tells it of the watches that ended
	f.expectThrottles(t, "one watch deleted and one ended", lamps())

	event := lamp(t, "lamp-2", 2*time.Hour)
	listing, err := nip99.Read(event)
	if err != nil {
		t.Fatal(err)
	}
	f.alerter.matched(f.clock.Now(), deleted, listing, watch.Version{ID: event.ID,
		CreatedAt: time.Unix(event.CreatedAt, 0)})
	f.expectThrottles(t, "a watch the store let go, matched", lamps())
}

// expectThrottles checks that the alerter keeps the throttles of the watches under want, and of none other.
func (f *alertFixture) expectThrottles(t *testing.T, step string, want ...watch.Key) {
	t.Helper()
	f.alerter.lock.Lock()
	got := slices.Collect(maps.Keys(f.alerter.watches))
	f.alerter.lock.Unlock()
	byKey := func(x, y watch.Key) int {
		return cmp.Or(strings.Compare(x.Owner, y.Owner), strings.Compare(x.ID, y.ID))
	}
	slices.SortFunc(got, byKey)
	slices.SortFunc(want, byKey)
	if !slices.Equal(got, want) {
		t.Errorf("%s: the alerter keeps the throttles of %v, want %v", step, got, want)
	}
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
	f := newAlertFixture(t)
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
