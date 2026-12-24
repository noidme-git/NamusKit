package executor

import (
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/plans"
)

// RunTimes are a run as the executor's journal records it: its number, its plan, and when each of the plan's steps
// started, and was done or failed.
type RunTimes struct {
	// Number is the run's number in the journal, from 1, as the executor's log names it.
	Number int
	// Plan is the plan the run runs.
	Plan plans.Plan
	// Steps are when the plan's steps started, and were done or failed, one for each step, in the plan's order.
	Steps []StepTimes
}

// StepTimes are when the executor started a step and when the step ended, done or failed for good, by Options.Now in
// whole seconds, in UTC; each is zero until it happens, and a step ends one way, once. A step starts once, before its
// first try: one a stop interrupted keeps the time it first started at when its run goes on. It's done once a try
// succeeds, so a step tried again is done after the waits between its tries. Each is the clock's reading as it was,
// so a clock set back between them gives an end before the start.
type StepTimes struct {
	// Started is when the executor started the step.
	Started time.Time
	// Done is when the step was done.
	Done time.Time
	// Failed is when the step failed for good, its end when a try's error was one trying again can't mend
	// (ErrFinal): its run ended there, and the steps after it never started.
	Failed time.Time
}

// Times gives the runs of the case whose ticket is ticket, the first first, finished or not, each with when its steps
// started, and were done or failed: the operator's record of each step. They aren't the proof the case's clocks are
// held to, since anyone who can write the executor's journal can change them: that's the case journal's move, a line
// of its hash chain, which its checkpoints sign, and which a plan makes last, once every other step is done. It reads
// the journal whole, as Open does, so it takes as long as the journal is, and it may be called while runs go on. It
// returns nil for a case with no runs; with a wrapped ErrDamaged, a journal whose records aren't runs the executor
// writes; and package journal's errors for a file it can't read, as after Close.
func (e *Executor) Times(ticket cases.TicketNumber) ([]RunTimes, error) {
	text := ticket.String()
	var found []*run
	if _, err := e.read(func(r *run) {
		if r.plan.Ticket == text {
			found = append(found, r)
		}
	}); err != nil {
		return nil, err
	}
	var times []RunTimes
	for _, r := range found {
		times = append(times, RunTimes{Number: r.number, Plan: r.plan, Steps: r.times})
	}
	return times, nil
}

// largestTime is 2^53 − 1, the largest number of seconds every JSON reader holds exactly, as the case journal's times
// are.
const largestTime = 1<<53 - 1

// isTime reports whether seconds is a time a record holds: from 1970 to 2^53 − 1 seconds after.
func isTime(seconds int64) bool {
	return seconds >= 0 && seconds <= largestTime
}
