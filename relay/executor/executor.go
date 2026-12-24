package executor

import (
	"context"
	"errors"
	"fmt"
	"io"
	"slices"
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/casejournal"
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
	// ErrDamaged is a journal record that isn't one the executor writes: a run that doesn't follow the one before
	// it, a step done out of order, or a record that's neither a plan nor a step done. The error that wraps it names
	// the line, the header line 1, never its text.
	ErrDamaged Error = "executor: a journal record that isn't one the executor writes"
	// ErrNotImported is an import step's event that the relay's store doesn't hold once it's imported, as when the
	// relay refused it without saying so: the step runs again, and the release after it waits until the store has
	// every one.
	ErrNotImported Error = "executor: an imported event the relay's store doesn't hold"
)

// Actor is who the case journal records the executor's moves as made by: the module that carried out the
// decision.
const Actor casejournal.Actor = "system:executor"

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
	// Now is the time a step is run at; nil means time.Now.
	Now func() time.Time
	// After times the executor's waits: it returns a channel that receives once d has passed, as time.After does,
	// which nil means.
	After func(d time.Duration) <-chan time.Time
	// Files are where the journal is kept, as package journal takes them; nil means the system's own.
	Files journal.Files
	// Random is where a new journal's generation and salt come from, as package journal takes it; nil means
	// crypto/rand.
	Random io.Reader
	// Log takes a line for each thing the executor recovers from; nil means none. A line names a run by its number
	// and a step by its place and kind, never what a plan names.
	Log func(line string)
}

// Executor runs plans and keeps the journal of their runs. Several goroutines may use it at once.
type Executor struct {
	journal *journal.Journal[record]
	name    string
	targets Targets
	now     func() time.Time
	after   func(d time.Duration) <-chan time.Time
	backoff Backoff
	log     func(line string)

	lock sync.Mutex
	runs map[int]*run // the runs that haven't finished, by number
	last int          // the last run's number, 0 before the first
}

// run is a run that hasn't finished.
type run struct {
	number  int
	plan    plans.Plan
	next    int  // the first step not yet done
	claimed bool // a Run or a Resume is running it
}

// Open opens the executor whose journal o names, making the journal when it isn't there, and reads back the runs it
// holds. It refuses a backoff it can't wait by, and a Runner that's nil or given for a kind the executor runs itself
// (ErrOptions); with a wrapped ErrDamaged, a journal whose records aren't runs it writes; with ErrNoTarget, a journal
// holding an unfinished run with a step whose target o doesn't give; and with package journal's refusals, a file it
// can't keep.
func Open(o Options) (*Executor, error) {
	if err := o.Targets.validate(); err != nil {
		return nil, err
	}
	backoff, err := o.Backoff.orDefault()
	if err != nil {
		return nil, err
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
		log: o.Log, runs: map[int]*run{}}
	if err := e.replay(); err != nil {
		j.Close()
		return nil, err
	}
	for _, r := range e.runs {
		if err := e.targets.check(r.plan.Steps[r.next:]); err != nil {
			j.Close()
			return nil, err
		}
	}
	return e, nil
}

// Run journals plan as a run of its case, then runs its steps in order, each once the one before it has succeeded,
// and journals each as it's done. A step that fails is run again after a wait, by the executor's Backoff, until it
// succeeds, and each failure is logged. It returns once the last step is done. It refuses, writing nothing, a plan
// plans.ParsePlan would refuse (strict.Errors), one with a step whose target the executor wasn't given (a wrapped
// ErrNoTarget), and one for a case whose last plan hasn't finished (ErrBusy). It returns ctx's error when ctx ends
// before the run finishes, as while it waits to run a step again, and the journal's when a record can't be written:
// then the run stays in the journal, unfinished, and Resume goes on with it.
func (e *Executor) Run(ctx context.Context, plan plans.Plan) error {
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
	r, err := e.start(plan)
	if err != nil {
		return err
	}
	return e.finish(ctx, r)
}

// Resume runs every run the journal holds that hasn't finished, and that no Run or Resume is running, from the step
// it stopped at, each as Run does, the runs of different cases side by side. It returns once each has finished or
// stopped, with what stopped them, joined.
func (e *Executor) Resume(ctx context.Context) error {
	e.lock.Lock()
	var waiting []*run
	for _, number := range slices.Sorted(mapKeys(e.runs)) {
		if r := e.runs[number]; !r.claimed {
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

// start journals plan as a new run, claimed for the caller. It refuses a plan for a case with a run that hasn't
// finished.
func (e *Executor) start(plan plans.Plan) (*run, error) {
	e.lock.Lock()
	defer e.lock.Unlock()
	for _, r := range e.runs {
		if r.plan.Ticket == plan.Ticket {
			return nil, ErrBusy
		}
	}
	r := &run{number: e.last + 1, plan: plan, claimed: true}
	if err := e.journal.Append(record{Run: r.number, Plan: &plan}); err != nil {
		return nil, err
	}
	e.last = r.number
	e.runs[r.number] = r
	return r, nil
}

// finish runs r's steps from the first not done, journaling each as it's done, until the last is done, a record
// can't be written or ctx ends; then it lets r go.
func (e *Executor) finish(ctx context.Context, r *run) error {
	defer e.release(r)
	for index := r.next; index < len(r.plan.Steps); index++ {
		if err := e.try(ctx, r, index); err != nil {
			return err
		}
		done := index
		if err := e.journal.Append(record{Run: r.number, Done: &done}); err != nil {
			return err
		}
		e.done(r)
	}
	return nil
}

// try runs r's step at index until it succeeds, waiting by the backoff after each failure, which it logs, or until
// ctx ends, whose error it returns.
func (e *Executor) try(ctx context.Context, r *run, index int) error {
	step := r.plan.Steps[index]
	for failures := 1; ; failures++ {
		if err := ctx.Err(); err != nil {
			return err
		}
		err := e.targets.run(ctx, e.now(), r.plan, step)
		if err == nil {
			return nil
		}
		if ctx.Err() != nil {
			return ctx.Err()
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

// done records in memory that r's next step is done, and lets r go from the runs that haven't finished once it was
// the last.
func (e *Executor) done(r *run) {
	e.lock.Lock()
	defer e.lock.Unlock()
	r.next++
	if r.next == len(r.plan.Steps) {
		delete(e.runs, r.number)
	}
}

// release lets r go, so a Resume may run it.
func (e *Executor) release(r *run) {
	e.lock.Lock()
	defer e.lock.Unlock()
	r.claimed = false
}

// replay reads the journal's records into the executor's runs.
func (e *Executor) replay() error {
	line := 1 // the header
	return e.journal.Replay(func(rec record) error {
		line++
		if err := e.apply(rec); err != nil {
			return fmt.Errorf("executor %s: line %d: %w", e.name, line, err)
		}
		return nil
	})
}

// apply applies a record read back to the executor's runs: a plan starts the run after the last, and a step done
// is the next of a run that hasn't finished.
func (e *Executor) apply(rec record) error {
	switch {
	case rec.Plan != nil && rec.Done == nil && rec.Run == e.last+1:
		e.last = rec.Run
		e.runs[rec.Run] = &run{number: rec.Run, plan: *rec.Plan}
		return nil
	case rec.Plan == nil && rec.Done != nil:
		r, found := e.runs[rec.Run]
		if !found || *rec.Done != r.next {
			return ErrDamaged
		}
		r.next++
		if r.next == len(r.plan.Steps) {
			delete(e.runs, r.number)
		}
		return nil
	}
	return ErrDamaged
}

// logf writes a line to the executor's log, when it has one.
func (e *Executor) logf(format string, values ...any) {
	if e.log != nil {
		e.log(fmt.Sprintf(format, values...))
	}
}

// record is one record of the journal: a run's plan, which starts it, or a step of it done.
type record struct {
	// Run is the run's number, from 1, each run's one more than the run before it.
	Run int `json:"run"`
	// Plan is the run's plan, on the record that starts it.
	Plan *plans.Plan `json:"plan,omitempty"`
	// Done is the place of the step done, from 0, on a record of a step.
	Done *int `json:"done,omitempty"`
}

// mapKeys is a sequence of m's keys.
func mapKeys[K comparable, V any](m map[K]V) func(yield func(K) bool) {
	return func(yield func(K) bool) {
		for key := range m {
			if !yield(key) {
				return
			}
		}
	}
}
