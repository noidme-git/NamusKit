package main

import (
	"cmp"
	"context"
	"crypto/sha256"
	"fmt"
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

// countAlerts counts the alerts the throttles give, each handed on to be pushed.
const countAlerts = "alerts"

// alertCountNames are the names of the outcomes the alerter counts.
func alertCountNames() []string {
	return []string{countAlerts}
}

// alerter paces each watch's alerts with a throttle of its own (watch.Throttle), and hands each alert a throttle
// gives on to send. It keeps a watch's pace in memory, from the first listing that matches it, and counts the
// listings new to it since its device last saw what its search finds: since the watch was put, for one put while the
// matcher runs; or for one put before, since the time the alerter counts from, where the follower resumed reading
// the listings, or the matcher's start for a follower that reads them all, so a backfill alerts of nothing a device
// had seen. A watch put again with the same search and quiet period, as its device renews it, keeps its pace and
// what was counted; one put again with another starts afresh, from when it was put; and one deleted or ended is
// dropped (drop). Several goroutines may use it at once.
type alerter struct {
	store *watchstore.Store
	most  func() int // the most listings a throttle tells apart, when it's made
	send  func(alert)
	count func(name string, n int)

	lock    sync.Mutex
	since   time.Time            // the time the watches put before the matcher started count from
	watches map[watch.Key]*paced // what the alerter keeps of each watch put or matched since then
}

// paced is what the alerter keeps of one watch: a digest of the search and quiet period it paces, the time it counts
// from, and its throttle, from the first listing that matches.
type paced struct {
	search   [sha256.Size]byte
	since    time.Time
	throttle *watch.Throttle
}

// newAlerter makes an alerter of the watches store keeps, which counts from since those put before the matcher
// started, makes each throttle to tell apart most() listings, hands each alert on to send, which mustn't wait, and
// counts with count.
func newAlerter(store *watchstore.Store, since time.Time, most func() int, send func(alert),
	count func(name string, n int)) *alerter {
	return &alerter{store: store, most: most, send: send, count: count, since: since,
		watches: map[watch.Key]*paced{}}
}

// put tells the alerter of w, which its device put under key at now: a new watch, or one put again with another
// search or quiet period, counts the listings published after now; one put again with the same keeps its pace.
func (a *alerter) put(key watch.Key, w watch.Watch, now time.Time) {
	a.lock.Lock()
	defer a.lock.Unlock()
	search := searchOf(w)
	if p, isKept := a.watches[key]; isKept && p.search == search {
		return
	}
	a.watches[key] = &paced{search: search, since: laterOf(a.since, now)}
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
		a.alert(alert{key: key, count: count})
	}
}

// add counts l, in version v, in the throttle of the watch under key at now, and returns the count of the alert the
// throttle sends now: zero for none, or for a watch the store no longer keeps. Its caller holds the lock while add
// reads the store, so a watch deleted meanwhile is dropped after it, never kept again.
func (a *alerter) add(now time.Time, key watch.Key, l nip99.Listing, v watch.Version) int {
	w, isKept := a.store.Get(key)
	if !isKept {
		return 0
	}
	p := a.pace(key, w, now)
	if p.throttle == nil {
		p.throttle = watch.NewThrottle(w.QuietPeriod, a.most(), p.since)
	}
	return p.throttle.Add(now, l, v)
}

// pace returns what the alerter keeps of w, the watch under key, at now: what it kept, while w's search is the one it
// paces; afresh from now when it's another, as when w's device has put it again with another search and the API has
// yet to say so; and for a watch the alerter keeps nothing of, put before the matcher started, afresh from the time
// the alerter counts from.
func (a *alerter) pace(key watch.Key, w watch.Watch, now time.Time) *paced {
	search := searchOf(w)
	p, isKept := a.watches[key]
	switch {
	case !isKept:
		p = &paced{search: search, since: a.since}
	case p.search != search:
		p = &paced{search: search, since: laterOf(a.since, now)}
	default:
		return p
	}
	a.watches[key] = p
	return p
}

// removed stops counting, in each watch's throttle, every listing drop reports, given its address and the newest
// version of it counted, so none of them alerts.
func (a *alerter) removed(drop func(listing nostr.Address, v watch.Version) bool) {
	a.lock.Lock()
	defer a.lock.Unlock()
	for _, p := range a.watches {
		if p.throttle != nil {
			p.throttle.Remove(drop)
		}
	}
}

// due sends the alerts due at now, of the watches whose quiet period has ended with listings counted, by owner, then
// ID.
func (a *alerter) due(now time.Time) {
	var alerts []alert
	a.lock.Lock()
	for key, p := range a.watches {
		if p.throttle == nil {
			continue
		}
		if count := p.throttle.Due(now); count > 0 {
			alerts = append(alerts, alert{key: key, count: count})
		}
	}
	a.lock.Unlock()
	slices.SortFunc(alerts, func(x, y alert) int {
		return cmp.Or(strings.Compare(x.key.Owner, y.key.Owner), strings.Compare(x.key.ID, y.key.ID))
	})
	for _, due := range alerts {
		a.alert(due)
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

// alert counts an alert and sends it.
func (a *alerter) alert(due alert) {
	a.count(countAlerts, 1)
	a.send(due)
}

// searchOf is a digest of what w finds and how often it alerts: its cells, topics, labels and kinds, and its quiet
// period, each string quoted, so a watch put again with any of them changed starts afresh.
func searchOf(w watch.Watch) [sha256.Size]byte {
	digest := sha256.New()
	_, _ = fmt.Fprintf(digest, "%q %q %q %q %d %d", w.Cells, w.Topics, w.LabelNamespace, w.Labels, w.Kinds,
		w.QuietPeriod) // a hash's Write never fails
	return [sha256.Size]byte(digest.Sum(nil))
}

// laterOf is the later of two times.
func laterOf(x, y time.Time) time.Time {
	if x.After(y) {
		return x
	}
	return y
}
