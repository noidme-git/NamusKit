package rights

import (
	"maps"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
)

// Class is the clock class data-rights requests run on: the name an operator's clock table (package cases) gives
// their clock under, and every case this package opens runs on.
const Class = "rights"

// The period an operator answers a data-rights request within, from when the request's case opens: the time its
// clock gives to resolve it.
const (
	// DefaultPeriod is the period of an operator whose table names no clock for Class: 30 days.
	DefaultPeriod = 30 * 24 * time.Hour
	// LongestPeriod is the longest period an operator may publish: 90 days.
	LongestPeriod = 90 * 24 * time.Hour
)

// Clocks is table with the clock data-rights requests run on, under Class: the table's own, when it names one, or
// else one that resolves a request within DefaultPeriod and sets no point to warn or page. The operator's case store
// opens its cases on the table Clocks gives, so a request's case is due when its period ends, and the case's clock
// warns, pages and tells a missed resolution as every case's does (cases.Scan). It refuses (ErrPeriod) a clock for
// Class that resolves a request later than LongestPeriod after it opens, or not at all. It leaves table as it was,
// and keeps its other clocks and the points of Class's.
func Clocks(table cases.Table) (cases.Table, error) {
	clock, named := table[Class]
	if !named {
		clock = cases.Clock{ResolveWithin: DefaultPeriod}
	}
	if err := checkPeriod(clock); err != nil {
		return nil, err
	}
	clocks := maps.Clone(table)
	if clocks == nil {
		clocks = cases.Table{}
	}
	clocks[Class] = clock
	return clocks, nil
}

// checkPeriod refuses (ErrPeriod) a clock for data-rights requests that resolves them later than LongestPeriod after
// they open, or not at all.
func checkPeriod(clock cases.Clock) error {
	if clock.ResolveWithin <= 0 || clock.ResolveWithin > LongestPeriod {
		return ErrPeriod
	}
	return nil
}
