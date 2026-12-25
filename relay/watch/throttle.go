package watch

import (
	"time"

	"github.com/noidme-git/NamusKit/relay/nip99"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// Throttle paces one watch's alerts, so its device hears of new listings at most once each quiet period: the first
// listing that matches after a quiet period is sent at once, as an alert of one, and those that match within the
// period after it are counted, then sent together, as one alert with their count, when the period ends. That alert
// starts the next period; a period in which none matched ends with no alert, and the next match sends at once.
//
// It counts the listings new to the watch: those published after its last alert, as their published_at says, which
// is how a device tells a listing new to a search, published after it last looked. An alert sends the device to
// search for itself. So an edit of a listing that has alerted, as when its seller bumps it or marks it sold, alerts no
// more. Nor does a listing published at or before the last alert that reaches the matcher only after it: the device
// finds a listing in its own search only once the relay holds it, so the search the alert sends it to finds this one
// when the relay held it by then, as when the matcher was behind, and else a later search does, at the next alert or
// when its person looks; there the device takes it for new only when it was published after the device last looked.
// A listing that gives no published_at counts as published when it matches. Before the first alert, every listing
// that matches is new. The relay must keep a listing's published_at as its first version gave it, or each edit could
// pass for new.
//
// A listing counts once in an alert, by its address, however often it's published while the alert waits, as when its
// seller edits it. A listing never alerts once it has ended, as its newest version's expiration (NIP-40) says, nor
// once it's removed, deleted or taken down.
//
// It tells apart at most a bound of listings while an alert waits, so what one watch holds stays bounded however many
// match: it counts those past the bound too, but can't tell when one of them comes again, ends or is removed.
//
// A matcher keeps one Throttle for each watch, in memory, and asks for the alert due (Due) at the time Next gives.
// A Throttle takes the time as a value, never from a clock, and isn't for several goroutines at once.
type Throttle struct {
	period  time.Duration
	most    int                         // the most listings counted that it tells apart
	last    time.Time                   // when the last alert was sent; zero before the first
	counted map[nostr.Address]time.Time // the listings counted since the last alert, each with its end (zero: never)
	past    int                         // the listings counted past the most it tells apart
}

// NewThrottle returns a throttle whose alerts come at most once each period, such as a watch's QuietPeriod, and that
// tells apart at most the most listings while an alert waits, such as the Limits' MaxCounted. A period of zero or
// below sends each new listing at once; a most of zero or below tells none apart.
func NewThrottle(period time.Duration, most int) *Throttle {
	return &Throttle{period: max(period, 0), most: max(most, 0), counted: make(map[nostr.Address]time.Time)}
}

// Add counts listing l, which matched the watch at now and ends at ends, as its event's expiration says, or never for
// the zero Time, and returns how many listings the alert it sends now counts: zero when it sends none, as while the
// quiet period after the last alert runs, when l waits for the alert at its end. It doesn't count l, and sends
// nothing, when l was published at or before the last alert, as its published_at says, or as of now when it gives
// none. Nor when l has ended by now: then it drops the version of l counted before, as a listing's newest version
// says when it ends.
func (t *Throttle) Add(now time.Time, l nip99.Listing, ends time.Time) int {
	if hasEnded(ends, now) {
		delete(t.counted, l.Address)
		return 0
	}
	published := l.Published
	if published.IsZero() {
		published = now
	}
	if !published.After(t.last) {
		return 0
	}
	if _, isCounted := t.counted[l.Address]; isCounted || len(t.counted) < t.most {
		t.counted[l.Address] = ends
	} else {
		t.past++
	}
	if now.Before(t.quietUntil()) {
		return 0
	}
	return t.send(now)
}

// Due returns how many listings the alert due at now counts: those counted while the quiet period ran that haven't
// ended, once it has ended; zero while it runs, or when there are none.
func (t *Throttle) Due(now time.Time) int {
	if now.Before(t.quietUntil()) {
		return 0
	}
	return t.send(now)
}

// Remove stops counting listing, deleted or taken down while its alert waits, so it never alerts: an alert whose
// every listing is removed isn't sent. An alert already sent can't be taken back.
func (t *Throttle) Remove(listing nostr.Address) {
	delete(t.counted, listing)
}

// Next is when the alert of the listings counted is due, the end of the quiet period; false when none are counted.
func (t *Throttle) Next() (time.Time, bool) {
	return t.quietUntil(), len(t.counted)+t.past > 0
}

// quietUntil is when the quiet period after the last alert ends; long past before the first.
func (t *Throttle) quietUntil() time.Time {
	return t.last.Add(t.period)
}

// send drops the listings counted that have ended by now and, when any are left, sends their alert: it returns their
// count, and starts the quiet period after it.
func (t *Throttle) send(now time.Time) int {
	for listing, ends := range t.counted {
		if hasEnded(ends, now) {
			delete(t.counted, listing)
		}
	}
	count := len(t.counted) + t.past
	if count > 0 {
		t.last = now
		clear(t.counted)
		t.past = 0
	}
	return count
}

// hasEnded reports whether a listing that ends at ends, or never for the zero Time, has ended by now: a relay drops
// an event after its expiration date (NIP-40), so it's still there at that second.
func hasEnded(ends, now time.Time) bool {
	return !ends.IsZero() && now.After(ends)
}
