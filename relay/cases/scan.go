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

// Scan is an alert for each promise of the open cases that isn't kept and has come to a point on its clock at now:
// Warn from the class's WarnBefore before its due time, Page from its PageBefore, and Missed from the due time on.
// It takes the due times a case was opened with and the points from its class's clock in table; a promise whose
// class the table no longer names is still Missed at its due time, with no points before it. A held case's
// resolution keeps running. The alerts come in the order of the cases, each case's acknowledgement before its
// resolution; nil when there are none. It tells every point each time it's asked: the caller keeps which alerts it
// has sent.
func Scan(now time.Time, open []Case, table Table) []Alert {
	var alerts []Alert
	for _, c := range open {
		clock := table.clockFor(c.Class)
		for _, promise := range []struct {
			promise Promise
			due     time.Time
			keptBy  State
		}{
			{Acknowledgement, c.Due.Acknowledge, Acknowledged},
			{Resolution, c.Due.Resolve, Decided},
		} {
			if promise.due.IsZero() || c.hasBeen(promise.keptBy) {
				continue
			}
			if level, isAt := clock.level(now, promise.due); isAt {
				alerts = append(alerts, Alert{Number: TicketNumberOf(c.ID), Class: c.Class, Promise: promise.promise,
					Due: promise.due, Level: level})
			}
		}
	}
	return alerts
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
