package executor

import (
	"context"
	"fmt"
	"time"

	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/plans"
)

// Targets are what a plan's steps act on, one for each kind of step. A step whose target isn't given makes its plan
// refused (ErrNoTarget), so an instance gives the targets of the steps its plans hold: a plan leaves out the steps
// for a module the instance doesn't run.
type Targets struct {
	// Cases is the case journal a move moves the plan's case in.
	Cases *casejournal.Store
	// Runners run the steps whose targets the operator's wiring makes, one for each kind: seal, forget, label,
	// unlabel, notify-author and notify-reporter.
	Runners map[plans.Kind]Runner
}

// Runner runs the steps of one kind whose target the operator's wiring makes: sealing evidence into the evidence
// store, making a module forget a key, publishing or withdrawing the operator's labels, or telling an author or a
// reporter the outcome.
type Runner interface {
	// Run does step, of plan: it's idempotent, so a second run of a step already done changes nothing and succeeds.
	// It returns an error when it can't, as when ctx ends first; then the executor runs it again later. Its errors
	// name what failed, never a value the step names, as the executor logs them.
	Run(ctx context.Context, plan plans.Plan, step plans.Step) error
}

// runnerKinds are the kinds of step the executor gives to a Runner.
var runnerKinds = []plans.Kind{plans.KindSeal, plans.KindForget, plans.KindLabel, plans.KindUnlabel,
	plans.KindNotifyAuthor, plans.KindNotifyReporter}

// validate refuses targets with a Runner that's nil, or given for a kind the executor runs itself.
func (t Targets) validate() error {
	for kind, runner := range t.Runners {
		if runner == nil || !isRunnerKind(kind) {
			return ErrOptions
		}
	}
	return nil
}

// check refuses steps with one whose target isn't given, naming its kind.
func (t Targets) check(steps []plans.Step) error {
	for _, step := range steps {
		if !t.has(step) {
			return fmt.Errorf("%w: %s", ErrNoTarget, step.Kind)
		}
	}
	return nil
}

// has reports whether the targets give what step acts on.
func (t Targets) has(step plans.Step) bool {
	switch {
	case step.Kind == plans.KindMove:
		return t.Cases != nil
	case isRunnerKind(step.Kind):
		return t.Runners[step.Kind] != nil
	}
	return false
}

// run does step, of plan, at the time at, on its target.
func (t Targets) run(ctx context.Context, at time.Time, plan plans.Plan, step plans.Step) error {
	if step.Kind == plans.KindMove {
		return t.move(plan, step.To)
	}
	return t.Runners[step.Kind].Run(ctx, plan, step)
}

// move moves plan's case to the state to in the case journal, by the executor; a case that stands there already
// was moved before, and isn't moved again.
func (t Targets) move(plan plans.Plan, to cases.State) error {
	number, err := cases.ParseTicketNumber(plan.Ticket)
	if err != nil {
		return err
	}
	file, found := t.Cases.Get(number)
	if !found {
		return casejournal.ErrNoCase
	}
	if file.Case.State() == to {
		return nil
	}
	_, err = t.Cases.Apply(number, casejournal.Move(to), Actor)
	return err
}

// isRunnerKind reports whether the executor gives steps of kind to a Runner.
func isRunnerKind(kind plans.Kind) bool {
	for _, runnerKind := range runnerKinds {
		if kind == runnerKind {
			return true
		}
	}
	return false
}
