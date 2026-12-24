package intake

import (
	"errors"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/ratelimit"
)

// Repeats are how an intake combines a reporter's repeated reports (SR6 step 4): a report by the key that made an
// earlier one, about the same subject, for the same reason, within Window of that first one, joins the first one's
// case and opens none, as Repeated. The window runs on the intake's clock, from when the first report came. It
// remembers the Most most recent first reports, so its memory stays bounded, and none from before it started: a
// repeat of a report it doesn't remember opens a case of its own. A report for an anonymous reason keeps no reporter,
// so it repeats none, and none repeats it.
type Repeats struct {
	// Window is how long after a first report its repeats join its case; DefaultRepeatWindow when zero.
	Window time.Duration
	// Most is how many first reports it remembers at once; DefaultMostRepeats when zero.
	Most int
}

// The repeats' defaults.
const (
	// DefaultRepeatWindow is a day, as SR6 combines repeats.
	DefaultRepeatWindow = 24 * time.Hour
	// DefaultMostRepeats is how many first reports an intake remembers when its Repeats don't say.
	DefaultMostRepeats = 1 << 16
)

// scopeReporter is the scope of the keyed hashes the repeats remember reporters under.
const scopeReporter ratelimit.Scope = "reporter"

// repeatKey is what makes a report a repeat of another: its reporter, as a keyed hash of their key, its subject and
// its reason.
type repeatKey struct {
	reporter string
	subject  cases.Subject
	reason   string
}

// firstReport is a first report the repeats remember: its case's number, when it came, and which remembering of its
// key it is, so a later one for the same key isn't forgotten in its place.
type firstReport struct {
	number cases.TicketNumber
	at     time.Time
	turn   uint64
}

// remembered is one remembering of a key, in the order they were remembered.
type remembered struct {
	key  repeatKey
	turn uint64
}

// repeats remembers first reports, for as long as their repeats join their cases.
type repeats struct {
	window time.Duration
	most   int
	keyer  ratelimit.Keyer
	byKey  map[repeatKey]firstReport
	order  []remembered // the oldest first
	turns  uint64
}

// newRepeats makes the repeats for r, keying reporters with keyer. It refuses a window or a count below zero.
func newRepeats(r Repeats, keyer ratelimit.Keyer) (*repeats, error) {
	if r.Window < 0 || r.Most < 0 {
		return nil, errors.New("repeats with a window or a count below zero")
	}
	if r.Window == 0 {
		r.Window = DefaultRepeatWindow
	}
	if r.Most == 0 {
		r.Most = DefaultMostRepeats
	}
	return &repeats{window: r.Window, most: r.Most, keyer: keyer, byKey: map[repeatKey]firstReport{}}, nil
}

// keyOf is the key of a report by the key reporter about subject for reason; the zero repeatKey, which is never
// remembered, for a report with no reporter, as one for an anonymous reason.
func (r *repeats) keyOf(reporter string, subject cases.Subject, reason string) repeatKey {
	if reporter == "" {
		return repeatKey{}
	}
	return repeatKey{reporter: r.keyer.Key(limitClass, scopeReporter, reporter).ID, subject: subject, reason: reason}
}

// first returns the number of the case of the first report key names, when one came within the window before now.
func (r *repeats) first(key repeatKey, now time.Time) (cases.TicketNumber, bool) {
	r.forgetBefore(now)
	first, isRemembered := r.byKey[key]
	if !isRemembered || !now.Before(first.at.Add(r.window)) {
		return cases.TicketNumber{}, false
	}
	return first.number, true
}

// remember remembers a first report key names, whose case is numbered number, as coming at now: in place of any it
// remembered for key, and forgetting the oldest it remembers when it would remember more than its most. It remembers
// nothing for the zero repeatKey, a report's with no reporter.
func (r *repeats) remember(key repeatKey, number cases.TicketNumber, now time.Time) {
	if key == (repeatKey{}) {
		return
	}
	r.turns++
	r.byKey[key] = firstReport{number: number, at: now, turn: r.turns}
	r.order = append(r.order, remembered{key: key, turn: r.turns})
	for len(r.order) > r.most {
		r.forgetOldest()
	}
}

// forgetBefore forgets the first reports whose window ended by now, oldest first.
func (r *repeats) forgetBefore(now time.Time) {
	for len(r.order) > 0 {
		first, isCurrent := r.byKey[r.order[0].key]
		if isCurrent && first.turn == r.order[0].turn && now.Before(first.at.Add(r.window)) {
			return
		}
		r.forgetOldest()
	}
}

// forgetOldest forgets the oldest remembering, and its first report when no later one took its place.
func (r *repeats) forgetOldest() {
	oldest := r.order[0]
	r.order = r.order[1:]
	if first, isCurrent := r.byKey[oldest.key]; isCurrent && first.turn == oldest.turn {
		delete(r.byKey, oldest.key)
	}
}
