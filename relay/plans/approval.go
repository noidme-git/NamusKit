package plans

import (
	"slices"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/cases"
)

// Hold is a decision to hold a case's live events out of sight until the case is decided (M-8): their author keeps
// them, in the hold store, and an Approval puts them back as they were.
type Hold struct {
	// Case is the case the events are held for: its reason is why, and its ID gives the ticket.
	Case cases.Case
	// Events are the events held, by ID.
	Events []string
}

// Approval is a decision to approve events held for review (M-10, SR8): each goes into the relay byte for byte as
// its author signed it, so it stays theirs.
type Approval struct {
	// Case is the case the events were held for: its reason is why, its ID gives the ticket, and its reporter, when
	// it left a way to reach them, is told.
	Case cases.Case
	// Events are the held events approved, by ID.
	Events []string
	// Author is the events' author's key, as 64 lowercase hex digits, when it's known: they're told.
	Author string
}

// Plan is the hold's plan on the instance in:
//
//  1. deny: a held ban of each event, first, so the gate stops serving it at once;
//  2. hold: copy the events into the hold store, byte for byte;
//  3. delete-events: delete them from the relay;
//  4. label: label them held, by their IDs alone, which only their author knows, when the instance labels holds;
//  5. move: the case is held.
//
// It refuses an instance that runs no write policy, which keeps the hold store (ErrNoHoldStore): there, the deletion
// would lose the events. It refuses too a case with no ID or a reason the ban list can't write, no events
// (ErrNoEvents), and an ID that isn't one (ErrValue).
func (h Hold) Plan(in Instance) (Plan, error) {
	plan, err := heldPlanFor(h.Case, h.Events, in)
	if err != nil {
		return Plan{}, err
	}
	steps := []Step{{Kind: KindDeny, Bans: heldBans(h.Events)}, {Kind: KindHold, Events: h.Events},
		{Kind: KindDeleteEvents, Events: h.Events}}
	if in.Labels.Holds {
		steps = append(steps, Step{Kind: KindLabel, Label: LabelHeld, Namespace: in.Labels.Namespace,
			Events: h.Events})
	}
	plan.Steps = in.only(append(steps, Step{Kind: KindMove, To: cases.Held}))
	return plan, plan.validate()
}

// Plan is the approval's plan on the instance in, which undoes a Hold's, step for step:
//
//  1. undeny: lift each event's held ban, first, so the relay's write policy doesn't refuse the import;
//  2. import: put the held events into the relay, byte for byte as the hold store keeps them;
//  3. release: drop them from the hold store, once they're in the relay;
//  4. unlabel: withdraw their held label, when the instance labels holds;
//  5. notify-author and notify-reporter: tell the author, when known, and the reporter, when the case has one, that
//     they were approved;
//  6. move: the case is decided.
//
// It publishes no label: the held events weren't public, and the instance's public labels say only removed, held or
// warning. It refuses an instance that runs no write policy, which keeps the hold store (ErrNoHoldStore); a case with
// no ID or a reason the ban list can't write; no events (ErrNoEvents); an ID that isn't one (ErrValue); and an author
// who isn't a key (ErrAuthor).
func (a Approval) Plan(in Instance) (Plan, error) {
	plan, err := heldPlanFor(a.Case, a.Events, in)
	if err != nil {
		return Plan{}, err
	}
	if a.Author != "" && !isHex64(a.Author) {
		return Plan{}, ErrAuthor
	}
	steps := []Step{{Kind: KindUndeny, Bans: heldBans(a.Events)}, {Kind: KindImport, Events: a.Events},
		{Kind: KindRelease, Events: a.Events}}
	if in.Labels.Holds {
		steps = append(steps, Step{Kind: KindUnlabel, Label: LabelHeld, Namespace: in.Labels.Namespace,
			Events: a.Events})
	}
	steps = append(steps, notices(a.Case, a.Author, OutcomeApproved)...)
	plan.Steps = in.only(append(steps, Step{Kind: KindMove, To: cases.Decided}))
	return plan, plan.validate()
}

// heldPlanFor is the plan for a hold or an approval of events on c, with no steps yet. It refuses what planFor
// refuses, an instance with no hold store, no events and an ID that isn't one.
func heldPlanFor(c cases.Case, events []string, in Instance) (Plan, error) {
	plan, err := planFor(c, in)
	switch {
	case err != nil:
		return Plan{}, err
	case !in.runs(ModulePolicy):
		return Plan{}, ErrNoHoldStore
	case len(events) == 0:
		return Plan{}, ErrNoEvents
	case slices.ContainsFunc(events, func(id string) bool { return !isHex64(id) }):
		return Plan{}, ErrValue
	}
	return plan, nil
}

// heldBans are the held bans of events.
func heldBans(events []string) []Ban {
	held := make([]Ban, len(events))
	for index, id := range events {
		held[index] = Ban{Type: bans.Held, Value: id}
	}
	return held
}
