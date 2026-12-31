package main

import (
	"cmp"
	"context"
	"errors"
	"slices"
	"strings"
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/nip99"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/watch"
	"github.com/noidme-git/NamusKit/relay/watchstore"
)

// dueEvery is how often the alerter looks for the alerts due at the end of a quiet period, so one comes at most this
// late.
const dueEvery = 5 * time.Second

// The outcomes the alerter counts.
const (
	// countAlerts counts the alerts the throttles give, each handed on to be pushed.
	countAlerts = "alerts"
	// countUnrecorded counts the alerts handed on whose time the store couldn't keep: once the matcher starts again,
	// the watch's throttle carries on from the alert before, and counts this one's listings again.
	countUnrecorded = "alerts.unrecorded"
)

// alertCountNames are the names of the outcomes the alerter counts.
func alertCountNames() []string {
	return []string{countAlerts, countUnrecorded}
}

// alerter paces each watch's alerts with a throttle of its own (watch.Throttle), and hands each alert a throttle
// gives on to send. The store keeps each watch's pace (watch.Pace) beside it: when its device put its search, which
// the watch counts the listings new to it from, and when its last alert went, which the alerter records as each alert
// goes. The alerter makes a watch's throttle from that pace when a listing first matches the watch, and keeps it in
// memory while the store keeps the pace: a watch put again with the same search, as its device renews it, keeps its
// throttle and what was counted; one the store starts afresh, put again with another search or in place of one
// deleted or ended, gets a throttle afresh, and what was counted before goes; and one deleted or ended is dropped
// (drop). So a watch carries on as it was once the matcher starts again: its throttle counts again each listing that
// waited for an alert, as the follower reads it again, and none an alert counted, and holds its first alert until
// the quiet period the last one began has run. Several goroutines may use it at once.
type alerter struct {
	store *watchstore.Store
	most  func() int // the most listings a throttle tells apart, when it's made
	send  func(alert)
	count func(name string, n int)

	lock sync.Mutex
	// watches holds the throttle of each watch matched since the matcher started.
	//
	// Bound: the watches the store keeps, its Limits' MaxWatches at most: add makes a throttle only for a watch the
	// store keeps as it's matched, and drop forgets the throttle of each watch the store lets go, deleted or ended, as
	// TestTheAlerterKeepsThrottlesOnlyOfTheStoresWatches shows.
	watches map[watch.Key]*paced
}

// paced is the throttle the alerter keeps of one watch, and the time the pace it was made from counts from, which the
// store sets afresh each time the watch starts afresh.
type paced struct {
	since    time.Time
	throttle *watch.Throttle
}

// newAlerter makes an alerter of the watches store keeps, with their paces, which makes each throttle to tell apart
// most() listings, hands each alert on to send, which mustn't wait, and counts with count.
func newAlerter(store *watchstore.Store, most func() int, send func(alert), count func(name string, n int)) *alerter {
	return &alerter{store: store, most: most, send: send, count: count, watches: map[watch.Key]*paced{}}
}

// drop forgets the watches under keys, deleted or ended, with what was counted for them.
func (a *alerter) drop(keys ...watch.Key) {
	a.lock.Lock()
	defer a.lock.Unlock()
	for _, key := range keys {
		delete(a.watches, key)
	}
}

// matched counts listing l, in version v, which matched the watch under key at now, and sends the alert the watch's
// throttle gives now, if any. It reads the watch as the store keeps it now, and does nothing for one that has gone.
func (a *alerter) matched(now time.Time, key watch.Key, l nip99.Listing, v watch.Version) {
	a.lock.Lock()
	count := a.add(now, key, l, v)
	a.lock.Unlock()
	if count > 0 {
		a.alert(now, alert{key: key, count: count})
	}
}

// add counts l, in version v, in the throttle of the watch under key at now, and returns the count of the alert the
// throttle sends now: zero for none, or for a watch the store no longer keeps. It makes the throttle from the pace
// the store keeps when the alerter has none for that pace: at the watch's first match since the matcher started, or
// since the store started the watch afresh. Its caller holds the lock while add reads the store, so a watch deleted
// meanwhile is dropped after it, never kept again.
func (a *alerter) add(now time.Time, key watch.Key, l nip99.Listing, v watch.Version) int {
	w, pace, isKept := a.store.Get(key)
	if !isKept {
		return 0
	}
	p, isPaced := a.watches[key]
	if !isPaced || !p.since.Equal(pace.Since) {
		p = &paced{since: pace.Since, throttle: watch.NewThrottle(w.QuietPeriod, a.most(), pace)}
		a.watches[key] = p
	}
	return p.throttle.Add(now, l, v)
}

// removed stops counting, in each watch's throttle, every listing drop reports, given its address and the newest
// version of it counted, so none of them alerts.
func (a *alerter) removed(drop func(listing nostr.Address, v watch.Version) bool) {
	a.lock.Lock()
	defer a.lock.Unlock()
	for _, p := range a.watches {
		p.throttle.Remove(drop)
	}
}

// due sends the alerts due at now, of the watches whose quiet period has ended with listings counted, by owner, then
// ID. A throttle whose pace the store no longer keeps, as its watch has gone or started afresh, sends nothing, and
// goes.
func (a *alerter) due(now time.Time) {
	var alerts []alert
	a.lock.Lock()
	for key, p := range a.watches {
		count := p.throttle.Due(now)
		if count == 0 {
			continue
		}
		if _, pace, isKept := a.store.Get(key); !isKept || !p.since.Equal(pace.Since) {
			delete(a.watches, key)
			continue
		}
		alerts = append(alerts, alert{key: key, count: count})
	}
	a.lock.Unlock()
	slices.SortFunc(alerts, func(x, y alert) int {
		return cmp.Or(strings.Compare(x.key.Owner, y.key.Owner), strings.Compare(x.key.ID, y.key.ID))
	})
	for _, due := range alerts {
		a.alert(now, due)
	}
}

// run sends the alerts due each dueEvery on clock, until ctx ends.
func (a *alerter) run(ctx context.Context, clock follow.Clock) {
	for {
		select {
		case <-ctx.Done():
			return
		case now := <-clock.After(dueEvery):
			a.due(now)
		}
	}
}

// alert counts an alert and sends it, then records now in the store as when its watch's last alert went, so the
// watch's throttle carries on from it once the matcher starts again. It sends first: an alert the matcher stops
// before recording, or the store fails to record, which is counted, goes again once the matcher starts again, as the
// throttle made again counts its listings again, rather than being lost. An alert whose watch has gone meanwhile has
// no pace to record.
func (a *alerter) alert(now time.Time, due alert) {
	a.count(countAlerts, 1)
	a.send(due)
	if err := a.store.Alerted(due.key, now); err != nil && !errors.Is(err, watchstore.ErrNotFound) {
		a.count(countUnrecorded, 1)
	}
}
