package cases

import (
	"maps"
	"slices"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// Clock is a class's clock: how soon its cases must be acknowledged and resolved, and how long before each due time
// the operator is warned, and then paged. A zero duration is none: no promise, no warning or no page. Its JSON, as a
// page gives it, is an object of config.Durations: acknowledgeWithin, resolveWithin, warnBefore and pageBefore, each
// left out for none, and one promise at least.
type Clock struct {
	// AcknowledgeWithin is how soon after a case opens it must be acknowledged.
	AcknowledgeWithin time.Duration
	// ResolveWithin is how soon after a case opens it must be decided.
	ResolveWithin time.Duration
	// WarnBefore is how long before a due time the operator is warned that it's coming.
	WarnBefore time.Duration
	// PageBefore is how long before a due time the operator's on-call is paged: sooner to the due time than the
	// warning.
	PageBefore time.Duration
}

// Due is when a case that opened at opened must be acknowledged and resolved on this clock: none for a promise the
// clock doesn't make. It depends on nothing else.
func (c Clock) Due(opened time.Time) Due {
	var due Due
	if c.AcknowledgeWithin > 0 {
		due.Acknowledge = opened.Add(c.AcknowledgeWithin)
	}
	if c.ResolveWithin > 0 {
		due.Resolve = opened.Add(c.ResolveWithin)
	}
	return due
}

// UnmarshalJSON reads a clock strictly, as a page gives it. It refuses a clock that promises neither an
// acknowledgement nor a resolution (NoPromise); a duration of no time, which a clock leaves out instead (NoTime);
// a point to warn or page that isn't shorter than the clock's shortest promise, which would come as a case opens
// (PointTooEarly); and a page point that isn't shorter than the warning, which would page first (PageBeforeWarning).
// A strict reader gives each refusal at its path under the clock's.
func (c *Clock) UnmarshalJSON(raw []byte) error {
	var wire wireClock
	if err := strict.Decode(raw, &wire); err != nil {
		return err
	}
	clock := Clock{
		AcknowledgeWithin: durationOf(wire.AcknowledgeWithin),
		ResolveWithin:     durationOf(wire.ResolveWithin),
		WarnBefore:        durationOf(wire.WarnBefore),
		PageBefore:        durationOf(wire.PageBefore),
	}
	var refusals strict.Collector
	if wire.AcknowledgeWithin == nil && wire.ResolveWithin == nil {
		refusals.Refuse("$", NoPromise)
	}
	for _, given := range []struct {
		path     string
		duration *config.Duration
	}{
		{"$.acknowledgeWithin", wire.AcknowledgeWithin}, {"$.resolveWithin", wire.ResolveWithin},
		{"$.warnBefore", wire.WarnBefore}, {"$.pageBefore", wire.PageBefore},
	} {
		if given.duration != nil && durationOf(given.duration) <= 0 {
			refusals.Refuse(given.path, NoTime)
		}
	}
	shortest := clock.shortestPromise()
	if shortest > 0 && clock.WarnBefore >= shortest {
		refusals.Refuse("$.warnBefore", PointTooEarly)
	}
	switch {
	case shortest > 0 && clock.PageBefore >= shortest:
		refusals.Refuse("$.pageBefore", PointTooEarly)
	case clock.WarnBefore > 0 && clock.PageBefore >= clock.WarnBefore:
		refusals.Refuse("$.pageBefore", PageBeforeWarning)
	}
	if err := refusals.Err(); err != nil {
		return err
	}
	*c = clock
	return nil
}

// shortestPromise is the shorter of the clock's promises it makes, or zero when it makes none.
func (c Clock) shortestPromise() time.Duration {
	switch {
	case c.AcknowledgeWithin > 0 && c.ResolveWithin > 0:
		return min(c.AcknowledgeWithin, c.ResolveWithin)
	case c.AcknowledgeWithin > 0:
		return c.AcknowledgeWithin
	}
	return max(c.ResolveWithin, 0)
}

// wireClock is a clock as a page gives it: a key left out, or given as null, stays nil.
type wireClock struct {
	AcknowledgeWithin *config.Duration `json:"acknowledgeWithin"`
	ResolveWithin     *config.Duration `json:"resolveWithin"`
	WarnBefore        *config.Duration `json:"warnBefore"`
	PageBefore        *config.Duration `json:"pageBefore"`
}

// durationOf is the duration d gives, or zero when it's left out.
func durationOf(d *config.Duration) time.Duration {
	if d == nil {
		return 0
	}
	return time.Duration(*d)
}

// Table names each class's Clock, as an operator's page sets them with counsel. Nothing here gives one: a nil or
// empty table names no clock, so a case runs on none until a page names its class. Its JSON is an object of clocks
// by class, each class 1 to 128 bytes of UTF-8.
type Table map[string]Clock

// UnmarshalJSON reads a table strictly, as a page gives it: each clock as Clock reads one, at its path, and each
// class's name refused with BadIdentifier, at the table's path, when it isn't one.
func (t *Table) UnmarshalJSON(raw []byte) error {
	var clocks map[string]Clock
	if err := strict.Decode(raw, &clocks); err != nil {
		return err
	}
	var refusals strict.Collector
	for _, class := range slices.Sorted(maps.Keys(clocks)) {
		if !isIdentifier(class) {
			refusals.Refuse("$", BadIdentifier)
		}
	}
	if err := refusals.Err(); err != nil {
		return err
	}
	*t = clocks
	return nil
}

// clockFor is the clock the table names for class: none, the zero Clock, for a class it doesn't name, or for no
// class.
func (t Table) clockFor(class string) Clock {
	if class == "" {
		return Clock{}
	}
	return t[class]
}

// Open is c opened at the time opened, kept to the second, in UTC: its trail started received then, and its due
// times set by its class's clock in table, or none when the table names no clock for its class. It refuses, with
// AlreadyOpened at the path, a case given with a trail or due times, and, with ParseCase's strict.Errors, a case
// ParseCase would refuse.
func Open(c Case, opened time.Time, table Table) (Case, error) {
	var refusals strict.Collector
	if len(c.Trail) > 0 {
		refusals.Refuse("$.trail", AlreadyOpened)
	}
	if c.Due != (Due{}) {
		refusals.Refuse("$.due", AlreadyOpened)
	}
	if err := refusals.Err(); err != nil {
		return Case{}, err
	}
	opened = time.Unix(opened.Unix(), 0).UTC()
	c.Due = table.clockFor(c.Class).Due(opened)
	c.Trail = []Step{{State: Received, At: opened}}
	if len(c.Evidence) == 0 {
		c.Evidence = nil
	}
	wireOf(c).check(&refusals)
	if err := refusals.Err(); err != nil {
		return Case{}, err
	}
	return c, nil
}
