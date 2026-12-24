package executor

import (
	"context"
	"fmt"
	"time"

	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/plans"
)

// Targets are what a plan's steps act on, one for each kind of step. A step whose target isn't given makes its plan
// refused (ErrNoTarget), so an instance gives the targets of the steps its plans hold: a plan leaves out the steps
// for a module the instance doesn't run.
type Targets struct {
	// Relay is the relay's own store, which delete-events deletes from: Strfry, for a relay that runs strfry.
	Relay Relay
	// Cases is the case journal a move moves the plan's case in.
	Cases *casejournal.Store
	// Runners run the steps whose targets the operator's wiring makes, one for each kind: seal, forget, label,
	// unlabel, notify-author and notify-reporter.
	Runners map[plans.Kind]Runner
}

// Relay is the relay's own store, as the executor changes it beside the relay, where its operator alone may.
type Relay interface {
	// Delete deletes every event filter takes from the store. It's idempotent: deleting what the store doesn't hold,
	// or deleted before, is no error. It returns an error when it can't, as when ctx ends first; then the executor
	// runs its step again later. Its errors name what failed, never a value the filter names.
	Delete(ctx context.Context, filter nostr.Filter) error
	// Import adds to the store the event raw holds, the JSON of one event as its author signed it, byte for byte as
	// it's given. Importing an event the store holds already is no error. Its errors name what failed, never a value
	// the event holds.
	Import(ctx context.Context, raw []byte) error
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
	case step.Kind == plans.KindDeleteEvents:
		return t.Relay != nil
	case step.Kind == plans.KindMove:
		return t.Cases != nil
	case isRunnerKind(step.Kind):
		return t.Runners[step.Kind] != nil
	}
	return false
}

// run does step, of plan, at the time at, on its target.
func (t Targets) run(ctx context.Context, at time.Time, plan plans.Plan, step plans.Step) error {
	switch step.Kind {
	case plans.KindDeleteEvents:
		return t.deleteEvents(ctx, step)
	case plans.KindMove:
		return t.move(plan, step.To)
	}
	return t.Runners[step.Kind].Run(ctx, plan, step)
}

// deleteEvents deletes from the relay what a delete-events step names, a filter at a time: its events by ID; each
// address's every version; every event by its keys; and every gift wrap tagged to its keys for wraps; those by and to
// a key dated at or before its until, when it gives one.
func (t Targets) deleteEvents(ctx context.Context, step plans.Step) error {
	var filters []nostr.Filter
	if len(step.Events) > 0 {
		filters = append(filters, nostr.Filter{IDs: step.Events})
	}
	for _, text := range step.Addresses {
		address, err := nostr.ParseAddress(text)
		if err != nil {
			return err
		}
		filter := nostr.Filter{Kinds: []nostr.Kind{address.Kind}, Authors: []string{address.PubKey}}
		if address.Kind.Class() == nostr.Addressable {
			filter.Tags = map[string][]string{"d": {address.Identifier}}
		}
		filters = append(filters, filter)
	}
	var until *int64
	if !step.Until.IsZero() {
		seconds := step.Until.Unix()
		until = &seconds
	}
	if len(step.Keys) > 0 {
		filters = append(filters, nostr.Filter{Authors: step.Keys, Until: until})
	}
	if len(step.WrapsTo) > 0 {
		filters = append(filters, nostr.Filter{Kinds: []nostr.Kind{giftWrapKind},
			Tags: map[string][]string{"p": step.WrapsTo}, Until: until})
	}
	for _, filter := range filters {
		if err := t.Relay.Delete(ctx, filter); err != nil {
			return err
		}
	}
	return nil
}

// giftWrapKind is a gift wrap's kind (NIP-59), whose one p tag names the key it's for.
const giftWrapKind nostr.Kind = 1059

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
