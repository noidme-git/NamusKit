package executor

import (
	"context"
	"errors"
	"fmt"
	"io"
	"maps"
	"slices"
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/plans"
)

// Error is a refusal of the package's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

const (
	// ErrOptions is options an executor can't run with.
	ErrOptions Error = "executor: options it can't run with"
	// ErrNoTarget is a step whose target the executor wasn't given. The error that wraps it names the step's kind.
	ErrNoTarget Error = "executor: a step whose target the executor wasn't given"
	// ErrBusy is a plan for a case whose last plan hasn't finished: Resume finishes that one first.
	ErrBusy Error = "executor: a plan for a case whose last plan hasn't finished"
	// ErrStale is a plan whose move its case can't make from where it stands, as one made before another decision
	// moved the case on. The error that wraps it wraps cases.NotAMove too.
	ErrStale Error = "executor: a plan whose move its case can't make from where it stands"
	// ErrDamaged is a journal record that isn't one the executor writes: a run that doesn't follow the one before
	// it; a step started out of order or twice, or done or failed out of order or before it started; a step's record
	// of a run that failed; a step's record without a time a record holds, or a plan's with one; a plan's record
	// ordered by one who isn't a member of staff, or a step's that names who ordered it; or a record that isn't
	// exactly one of a plan, a step's start, a step's end and a step's failure. The error that wraps it names the
	// line, the header line 1, never its text.
	ErrDamaged Error = "executor: a journal record that isn't one the executor writes"
	// ErrNotImported is an import step's event that the relay's store doesn't hold once it's imported, as when the
	// relay refused it without saying so: the step runs again, so the release after it waits until the store has
	// every one, and fails for good after Options.ImportTries tries.
	ErrNotImported Error = "executor: an imported event the relay's store doesn't hold"
	// ErrFinal is a step's failure that trying the step again can't mend, as for an event the hold store no longer
	// holds. A target's error that wraps it ends the step's run there, failed.
	ErrFinal Error = "executor: a failure that trying the step again can't mend"
	// ErrNotStaff is a run RunBy is asked for by one who isn't a member of staff, as casejournal.Actor.IsStaff
	// names one.
	ErrNotStaff Error = "executor: a run ordered by one who isn't a member of staff"
)

// final is err as a failure that trying the step again can't mend: it wraps ErrFinal, then err.
func final(err error) error {
	return fmt.Errorf("%w: %w", ErrFinal, err)
}

// Actor is who the case journal records the moves of the runs Run gives as made by: the module that carried out the
// decision. A run RunBy gives a member of staff moves its case as theirs.
const Actor casejournal.Actor = "system:executor"

// DefaultImportTries is how many times the executor tries an import step whose events the relay's store doesn't
// keep when Options don't say: five, the last about 15 seconds after the first by DefaultBackoff.
const DefaultImportTries = 5

// Options say where an executor keeps its journal, what its plans' steps act on, and what it takes from the
// program.
type Options struct {
	// Dir is the folder the journal is in. It must be there already, and be the program's own.
	Dir string
	// Name is the journal's file name in Dir.
	Name string
	// Targets are what the plans' steps act on.
	Targets Targets
	// Backoff is how long the executor waits before it runs a failed step again; the zero value means
	// DefaultBackoff.
	Backoff Backoff
	// ImportTries is how many times the executor tries an import step whose events the relay's store doesn't hold
	// once they're imported (ErrNotImported), as when the store holds an event's deletion or a newer version of it,
	// before the step fails for good, counted from when its run started or last went on after a stop; zero means
	// DefaultImportTries. It's zero or more.
	ImportTries int
	// Now is the time: each step's start and end are journaled at it, to the second, and a step is run at it; nil
	// means time.Now.
	Now func() time.Time
	// After times the executor's waits: it returns a channel that receives once d has passed, as time.After does,
	// which nil means.
	After func(d time.Duration) <-chan time.Time
	// Files are where the journal is kept, as package journal takes them; nil means the system's own.
	Files journal.Files
	// Random is where a new journal's generation and salt come from, as package journal takes it; nil means
	// crypto/rand.
	Random io.Reader
	// Log takes a line for each thing the executor recovers from, and for each step that fails for good; nil means
	// none. A line names a run by its number and a step by its place and kind, never what a plan names.
	Log func(line string)
}

// Executor runs plans and keeps the journal of their runs. Several goroutines may use it at once.
type Executor struct {
	journal     *journal.Journal[record]
	name        string
	targets     Targets
	now         func() time.Time
	after       func(d time.Duration) <-chan time.Time
	backoff     Backoff
	importTries int
	log         func(line string)

	lock sync.Mutex
	book book // the runs the journal's records make, each record journaled while the lock is held
}

// book is what a journal's records say of its runs: the last run's number, and the runs that haven't finished.
//
// Bound: one run for each case whose last plan hasn't finished, as Run refuses another plan for that case
// (ErrBusy), and a run leaves once it has finished or failed, as TestARunWaitsForItsCasesLastPlanToFinish and
// TestResumeReturnsOnceEachRunHasFinishedOrFailed show; the case journal bounds the cases.
type book struct {
	last int          // the last run's number, 0 before the first
	runs map[int]*run // the runs that haven't finished, by number
}

// run is a run, as the journal's records make it.
type run struct {
	number  int
	plan    plans.Plan
	by      casejournal.Actor // the member of staff who ordered it (RunBy); empty for the executor's own (Run)
	times   []StepTimes       // when each step started and ended, one for each step
	next    int               // the first step not yet done
	claimed bool              // a Run or a Resume is running it
}

// actor is who the case journal records r's move as made by: the member of staff who ordered it, or the executor.
func (r *run) actor() casejournal.Actor {
	if r.by == "" {
		return Actor
	}
	return r.by
}

// Open opens the executor whose journal o names, making the journal when it isn't there, and reads back the runs it
// holds. It refuses a backoff it can't wait by, import tries below zero, and a Runner that's nil or given for a kind
// the executor runs itself (ErrOptions); with a wrapped ErrDamaged, a journal whose records aren't runs it writes;
// with ErrNoTarget, a journal holding an unfinished run with a step whose target o doesn't give; and with package
// journal's refusals, a file it can't keep.
func Open(o Options) (*Executor, error) {
	if err := o.Targets.validate(); err != nil {
		return nil, err
	}
	backoff, err := o.Backoff.orDefault()
	if err != nil {
		return nil, err
	}
	if o.ImportTries < 0 {
		return nil, ErrOptions
	}
	if o.ImportTries == 0 {
		o.ImportTries = DefaultImportTries
	}
	if o.Now == nil {
		o.Now = time.Now
	}
	if o.After == nil {
		o.After = time.After
	}
	j, err := journal.Open[record](journal.Options{Dir: o.Dir, Name: o.Name, Files: o.Files, Random: o.Random,
		Log: o.Log})
	if err != nil {
		return nil, err
	}
	e := &Executor{journal: j, name: o.Name, targets: o.Targets, now: o.Now, after: o.After, backoff: backoff,
		importTries: o.ImportTries, log: o.Log}
	if e.book, err = e.read(nil); err != nil {
		j.Close()
		return nil, err
	}
	for _, r := range e.book.runs {
		if err := e.targets.check(r.plan.Steps[r.next:]); err != nil {
			j.Close()
			return nil, err
		}
	}
	return e, nil
}

// Run journals plan as a run of its case, then runs its steps in order, each once the one before it has succeeded,
// and journals when each starts, before its first try, and when it's done. A step that fails is run again after a
// wait, by the executor's Backoff, until it succeeds, and each failure is logged. But a failure that trying again
// can't mend, a target's error that wraps ErrFinal or an import's whose events the relay's store still doesn't hold
// after Options.ImportTries tries, ends the run: Run journals the step failed, runs none of the steps after it, and
// returns that failure, wrapping ErrFinal, so the case may take another plan. It returns nil once the last step is
// done. It refuses, writing nothing, a plan plans.ParsePlan would refuse (strict.Errors); one with a step whose target
// the executor wasn't given (a wrapped ErrNoTarget); one for a case whose last plan hasn't finished (ErrBusy); and one
// that moves its case, when the case can't make that move from where it stands (a wrapped ErrStale), or the case
// journal doesn't have it (casejournal.ErrNoCase). It returns ctx's error when ctx ends before the run finishes, as
// while it waits to run a step again; the journal's when a record can't be written; and cases.BadTime when the clock
// gives a time a record can't hold, as one before 1970, before the step it would date runs: then the run stays in the
// journal, unfinished, and Resume goes on with it.
func (e *Executor) Run(ctx context.Context, plan plans.Plan) error {
	return e.run(ctx, plan, "")
}

// RunBy runs plan as Run does, for by, the member of staff who ordered it: the run's move, the decision, is by them
// in the case journal, rather than by the executor (Actor), and the run's first record names them, so the run goes on
// as theirs after a stop. It refuses, writing nothing, a run for one who isn't a member of staff (ErrNotStaff), as
// casejournal.Actor.IsStaff names one, and then the plans Run refuses.
func (e *Executor) RunBy(ctx context.Context, plan plans.Plan, by casejournal.Actor) error {
	if !by.IsStaff() {
		return ErrNotStaff
	}
	return e.run(ctx, plan, by)
}

// run is Run, for by, a member of staff, or "" for the executor's own.
func (e *Executor) run(ctx context.Context, plan plans.Plan, by casejournal.Actor) error {
	written, err := plan.MarshalJSON()
	if err != nil {
		return err
	}
	// The run is the plan as journaled, so it shares nothing with the caller's.
	if plan, err = plans.ParsePlan(written); err != nil {
		return err
	}
	if err := e.targets.check(plan.Steps); err != nil {
		return err
	}
	r, err := e.start(plan, by)
	if err != nil {
		return err
	}
	return e.finish(ctx, r)
}

// Resume runs every run the journal holds that hasn't finished, and that no Run or Resume is running, from the step
// it stopped at, each as Run does, the runs of different cases side by side. It returns once each has finished,
// failed or stopped, with what failed or stopped them, joined. A run may wait long, as for a service that's down, so
// a program runs Resume beside the Runs of its new plans, rather than before them.
func (e *Executor) Resume(ctx context.Context) error {
	e.lock.Lock()
	var waiting []*run
	for _, number := range slices.Sorted(maps.Keys(e.book.runs)) {
		if r := e.book.runs[number]; !r.claimed {
			r.claimed = true
			waiting = append(waiting, r)
		}
	}
	e.lock.Unlock()
	stopped := make([]error, len(waiting))
	var group sync.WaitGroup
	for index, r := range waiting {
		group.Go(func() { stopped[index] = e.finish(ctx, r) })
	}
	group.Wait()
	return errors.Join(stopped...)
}

// Close closes the executor's journal. Call it once every Run and Resume has returned; each call after it returns
// package journal's ErrClosed.
func (e *Executor) Close() error {
	return e.journal.Close()
}

// start journals plan as a new run, by by, a member of staff, or "" for the executor's own, claimed for the caller.
// It refuses a plan for a case with a run that hasn't finished, then one whose move its case can't make: a case's
// runs start one at a time here, so of two decisions made from where a case stood, only the first runs.
func (e *Executor) start(plan plans.Plan, by casejournal.Actor) (*run, error) {
	e.lock.Lock()
	defer e.lock.Unlock()
	for _, r := range e.book.runs {
		if r.plan.Ticket == plan.Ticket {
			return nil, ErrBusy
		}
	}
	if err := e.targets.canMove(plan); err != nil {
		return nil, err
	}
	rec := record{Run: e.book.last + 1, Plan: &plan}
	if by != "" {
		rec.By = &by
	}
	r, err := e.write(rec)
	if err != nil {
		return nil, err
	}
	r.claimed = true
	return r, nil
}

// finish runs r's steps from the first not done, journaling each one's start before its first try, unless it started
// before a stop, and its end once it's done, until the last is done, a record can't be written or ctx ends; or until
// a step fails for good, whose failure it journals, ending r, and returns. Then it lets r go.
func (e *Executor) finish(ctx context.Context, r *run) error {
	defer e.release(r)
	for index := r.next; index < len(r.plan.Steps); index++ {
		if err := ctx.Err(); err != nil {
			return err
		}
		if r.times[index].Started.IsZero() {
			if err := e.journalStep(record{Run: r.number, Started: &index}); err != nil {
				return err
			}
		}
		err := e.try(ctx, r, index)
		switch {
		case err == nil:
			err = e.journalStep(record{Run: r.number, Done: &index})
		case errors.Is(err, ErrFinal):
			// Unless its record is written, the run stays unfinished, and a Resume tries the step again.
			if unwritten := e.journalStep(record{Run: r.number, Failed: &index}); unwritten != nil {
				return unwritten
			}
		}
		if err != nil {
			return err
		}
	}
	return nil
}

// try runs r's step at index until it succeeds, waiting by the backoff after each failure, which it logs, or until
// ctx ends, whose error it returns. A failure that trying again can't mend, one that wraps ErrFinal or the last of
// the executor's import tries the relay's store doesn't keep, it logs and returns, wrapping ErrFinal.
func (e *Executor) try(ctx context.Context, r *run, index int) error {
	step := r.plan.Steps[index]
	notKept := 0 // the tries whose events the relay's store didn't keep
	for failures := 1; ; failures++ {
		if err := ctx.Err(); err != nil {
			return err
		}
		err := e.targets.run(ctx, e.now(), r, index)
		if err == nil {
			return nil
		}
		if ctx.Err() != nil {
			return ctx.Err()
		}
		if errors.Is(err, ErrNotImported) {
			if notKept++; notKept >= e.importTries {
				err = final(err)
			}
		}
		if errors.Is(err, ErrFinal) {
			e.logf("executor: run %d, step %d of %d (%s) failed for good, so the run ends there: %v", r.number,
				index+1, len(r.plan.Steps), step.Kind, err)
			return err
		}
		wait := e.backoff.wait(failures)
		e.logf("executor: run %d, step %d of %d (%s) failed, %d in a row; trying again in %v: %v", r.number,
			index+1, len(r.plan.Steps), step.Kind, failures, wait, err)
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-e.after(wait):
		}
	}
}

// journalStep journals rec, a step's start, end or failure, of a run the caller is running, as write does.
func (e *Executor) journalStep(rec record) error {
	e.lock.Lock()
	defer e.lock.Unlock()
	_, err := e.write(rec)
	return err
}

// write journals rec, dated by the executor's clock when it's a step's, and applies it to the book, as Open applies it
// reading it back, so the book is always what the journal says; it returns the run rec is of. It refuses, journaling
// nothing, a time a record can't hold (cases.BadTime), as a clock before 1970 gives. The caller holds the lock.
func (e *Executor) write(rec record) (*run, error) {
	if rec.Plan == nil {
		at := e.now().Unix()
		if !isTime(at) {
			return nil, cases.BadTime
		}
		rec.At = &at
	}
	if err := e.journal.Append(rec); err != nil {
		return nil, err
	}
	return e.book.apply(rec)
}

// release lets r go, so a Resume may run it.
func (e *Executor) release(r *run) {
	e.lock.Lock()
	defer e.lock.Unlock()
	r.claimed = false
}

// read reads the journal's records into a new book, giving seen each run as the record of its plan is read, when seen
// isn't nil. A record that isn't one the executor writes stops it with ErrDamaged, naming its line.
func (e *Executor) read(seen func(r *run)) (book, error) {
	b := book{runs: map[int]*run{}}
	line := 1 // the header
	err := e.journal.Replay(func(rec record) error {
		line++
		r, err := b.apply(rec)
		if err != nil {
			return fmt.Errorf("executor %s: line %d: %w", e.name, line, err)
		}
		if rec.Plan != nil && seen != nil {
			seen(r)
		}
		return nil
	})
	return b, err
}

// apply applies rec, the journal's next record, to the book, and returns the run it's of: a plan starts the run
// after the last, by the member of staff it names, if any; a step's start is its run's next step's, once; a step's end
// is that step's once it has started, and finishes the run when it's the last; and a step's failure is that step's
// once it has started, and ends the run. A step's record holds the time it was and names no one, and a plan's holds
// no time. It refuses any other record with ErrDamaged.
func (b *book) apply(rec record) (*run, error) {
	if rec.Plan != nil {
		if rec.marks() > 0 || rec.At != nil || rec.Run != b.last+1 || rec.By != nil && !rec.By.IsStaff() {
			return nil, ErrDamaged
		}
		r := &run{number: rec.Run, plan: *rec.Plan, times: make([]StepTimes, len(rec.Plan.Steps))}
		if rec.By != nil {
			r.by = *rec.By
		}
		b.last = rec.Run
		b.runs[rec.Run] = r
		return r, nil
	}
	r, found := b.runs[rec.Run]
	if !found || rec.marks() != 1 || rec.At == nil || !isTime(*rec.At) || rec.By != nil {
		return nil, ErrDamaged
	}
	at, step := time.Unix(*rec.At, 0).UTC(), &r.times[r.next]
	switch {
	case rec.Started != nil && *rec.Started == r.next && step.Started.IsZero():
		step.Started = at
	case rec.Done != nil && *rec.Done == r.next && !step.Started.IsZero():
		step.Done = at
		r.next++
		if r.next == len(r.plan.Steps) {
			delete(b.runs, r.number)
		}
	case rec.Failed != nil && *rec.Failed == r.next && !step.Started.IsZero():
		step.Failed = at
		delete(b.runs, r.number)
	default:
		return nil, ErrDamaged
	}
	return r, nil
}

// logf writes a line to the executor's log, when it has one.
func (e *Executor) logf(format string, values ...any) {
	if e.log != nil {
		e.log(fmt.Sprintf(format, values...))
	}
}

// record is one record of the journal: a run's plan, which starts it, or a step of it started, done or failed for
// good, with the time it was.
type record struct {
	// Run is the run's number, from 1, each run's one more than the run before it.
	Run int `json:"run"`
	// Plan is the run's plan, on the record that starts it.
	Plan *plans.Plan `json:"plan,omitempty"`
	// By is the member of staff who ordered the run, on the record that starts a run RunBy gave; none for Run's.
	By *casejournal.Actor `json:"by,omitempty"`
	// Started is the place of the step started, from 0, on a record of a step's start.
	Started *int `json:"started,omitempty"`
	// Done is the place of the step done, from 0, on a record of a step's end.
	Done *int `json:"done,omitempty"`
	// Failed is the place of the step that failed for good, from 0, on a record of a step's failure, which ends its
	// run.
	Failed *int `json:"failed,omitempty"`
	// At is when the step started, was done or failed, on a record of any of them, in whole seconds since 1970.
	At *int64 `json:"at,omitempty"`
}

// marks is how many of a step's start, end and failure rec records.
func (rec record) marks() int {
	marked := 0
	for _, place := range []*int{rec.Started, rec.Done, rec.Failed} {
		if place != nil {
			marked++
		}
	}
	return marked
}
