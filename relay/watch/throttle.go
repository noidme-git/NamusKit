package watch

import (
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

// Throttle paces one watch's alerts, so its device hears of new listings at most once each quiet period: the first
// listing that matches after a quiet period is sent at once, as an alert of one, and those that match within the
// period after it are counted, then sent together, as one alert with their count, when the period ends. That alert
// starts the next period; a period in which none matched ends with no alert, and the next match sends at once.
//
// A matcher keeps one Throttle for each watch, in memory, and asks for the alert due (Due) at the time Next gives.
// A Throttle takes the time as a value, never from a clock, and isn't for several goroutines at once.
type Throttle struct {
	period  time.Duration
	quiet   time.Time // when the quiet period after the last alert ends; the zero Time before the first alert
	counted int       // the listings counted since the last alert
}

// NewThrottle returns a throttle whose alerts come at most once each period, such as a watch's QuietPeriod. A period
// of zero or below sends each match at once.
func NewThrottle(period time.Duration) *Throttle {
	return &Throttle{period: max(period, 0)}
}

// Add counts listing, which matched the watch at now, and returns how many listings the alert to send now counts:
// zero, when the quiet period after the last alert still runs and listing waits for the alert at its end.
func (t *Throttle) Add(now time.Time, listing nostr.Address) int {
	if now.Before(t.quiet) {
		t.counted++
		return 0
	}
	count := t.counted + 1
	t.sent(now)
	return count
}

// Due returns how many listings the alert due at now counts: those counted while the quiet period ran, once it has
// ended; zero while it runs, or when none were counted.
func (t *Throttle) Due(now time.Time) int {
	if now.Before(t.quiet) || t.counted == 0 {
		return 0
	}
	count := t.counted
	t.sent(now)
	return count
}

// Next is when the alert of the listings counted is due, the end of the quiet period; false when none are counted.
func (t *Throttle) Next() (time.Time, bool) {
	return t.quiet, t.counted > 0
}

// sent starts the quiet period after an alert sent at now.
func (t *Throttle) sent(now time.Time) {
	t.quiet = now.Add(t.period)
	t.counted = 0
}
