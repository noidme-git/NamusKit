package cases

import (
	"slices"
	"time"
)

// Alert says that one of a case's promises has come to a point on its clock. It names the case by its ticket
// number, never by its raw ID, and carries nothing the case was given.
type Alert struct {
	// Number is the case's ticket number.
	Number TicketNumber
	// Class is the case's clock class.
	Class string
	// Promise is what the case must have by Due.
	Promise Promise
	// Due is when the promise runs out.
	Due time.Time
	// Level is the point on the clock the promise has come to.
	Level Level
}

// Promise is what a case's clock promises: that the case is acknowledged, or that it's resolved, by a due time.
type Promise string

// The two promises a clock makes.
const (
	// Acknowledgement is the promise that the case is acknowledged by its Due.Acknowledge, kept once it has been.
	Acknowledgement Promise = "acknowledgement"
	// Resolution is the promise that the case is decided by its Due.Resolve, kept once it has been decided, even
	// if it's appealed later.
	Resolution Promise = "resolution"
)

// PromiseDue is one of a case's promises, and when it runs out.
type PromiseDue struct {
	// Promise is what the case must have by Due.
	Promise Promise
	// Due is when the promise runs out.
	Due time.Time
}

// Unkept is each promise the case's clock made that isn't kept yet, with its due time, the acknowledgement first: the
// acknowledgement until the case has been acknowledged, and the resolution until it has been decided, while it's held
// too. A promise its clock didn't make, with no due time, is never in it; nil when none runs.
func (c Case) Unkept() []PromiseDue {
	var unkept []PromiseDue
	for _, p := range []struct {
		PromiseDue
		keptBy State
	}{
		{PromiseDue{Acknowledgement, c.Due.Acknowledge}, Acknowledged},
		{PromiseDue{Resolution, c.Due.Resolve}, Decided},
	} {
		if !p.Due.IsZero() && !c.hasBeen(p.keptBy) {
			unkept = append(unkept, p.PromiseDue)
		}
	}
	return unkept
}

// Level is the point on its clock a promise has come to, as the class's clock places them before its due time.
type Level string

// The three points on a clock, in the order a promise comes to them.
const (
	// Warn is a promise within its clock's WarnBefore of its due time.
	Warn Level = "warn"
	// Page is a promise within its clock's PageBefore of its due time: the on-call is paged.
	Page Level = "page"
	// Missed is a promise whose due time has come, and which isn't kept.
	Missed Level = "missed"
)

// Scan is an alert for each promise of the open cases that isn't kept, has come to a point on its clock at now, and
// hasn't been told at that point: Warn from the class's WarnBefore before its due time, Page from its PageBefore, and
// Missed from the due time on. It takes the due times a case was opened with and the points from its class's clock
// in table; a promise whose class the table no longer names is still Missed at its due time, with no points before
// it. A held case's resolution keeps running.
//
// sent is the alerts already sent, as the caller keeps them: at least the last one for each case's promise and
// level, and any more change nothing. An alert is left out when one sent names the same case, promise and due time
// at its point or a later one, so each point is told once, and none after a later one, as when a page has moved its
// class's points. The alerts come in the order of the cases, each case's acknowledgement before its resolution; nil
// when there are none.
func Scan(now time.Time, open []Case, table Table, sent []Alert) []Alert {
	told := map[promiseAt]int{}
	for _, a := range sent {
		at := promiseAt{a.Number, a.Promise, a.Due.Unix()}
		told[at] = max(told[at], a.Level.rank())
	}
	var alerts []Alert
	for _, c := range open {
		clock := table.clockFor(c.Class)
		number := TicketNumberOf(c.ID)
		for _, p := range c.Unkept() {
			level, isAt := clock.level(now, p.Due)
			if isAt && level.rank() > told[promiseAt{number, p.Promise, p.Due.Unix()}] {
				alerts = append(alerts, Alert{Number: number, Class: c.Class, Promise: p.Promise, Due: p.Due,
					Level: level})
			}
		}
	}
	return alerts
}

// promiseAt names one of a case's promises, by its ticket number, what it promises and its due time in seconds.
type promiseAt struct {
	number  TicketNumber
	promise Promise
	due     int64
}

// rank orders the levels as a promise comes to them, from 1 for Warn; 0 for a level that isn't one.
func (l Level) rank() int {
	switch l {
	case Warn:
		return 1
	case Page:
		return 2
	case Missed:
		return 3
	}
	return 0
}

// hasBeen reports whether the case's trail has been in state.
func (c Case) hasBeen(state State) bool {
	return slices.ContainsFunc(c.Trail, func(step Step) bool { return step.State == state })
}

// level is the point a promise due at due has come to on the clock at now; false before the first.
func (c Clock) level(now, due time.Time) (Level, bool) {
	switch {
	case !now.Before(due):
		return Missed, true
	case c.PageBefore > 0 && !now.Before(due.Add(-c.PageBefore)):
		return Page, true
	case c.WarnBefore > 0 && !now.Before(due.Add(-c.WarnBefore)):
		return Warn, true
	}
	return "", false
}
