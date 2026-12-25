package plans

import (
	"encoding/json"
	"slices"
	"strconv"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// The plan-wide problems, beside a step's.
const (
	// BadWhy is a reason that isn't a reason id the ban list writes: 1 to 64 bytes of lowercase letters, digits, "."
	// and "-", as a refusal's rule is (package nostr).
	BadWhy strict.Problem = "not a reason id: 1 to 64 bytes of lowercase letters, digits, . and -"
	// MoveNotLast is a move before a plan's last step: a plan moves its case once everything else is done, so the
	// move's time is when the decision was carried out.
	MoveNotLast strict.Problem = "a move before the plan's last step"
)

// Plan is what one decision on a case does, step by step: the case's ticket, the reason the decision gives, and the
// steps, in the order they run. An executor runs them in that order, each once it has seen the one before succeed,
// and records each run. Every step is idempotent, so after a stop the executor runs again the step it was running.
// Its JSON is ParsePlan's; MarshalJSON writes it, and UnmarshalJSON reads it as ParsePlan does.
type Plan struct {
	// Ticket is the case's ticket number, as cases.TicketNumber writes it.
	Ticket string
	// Why is the decision's reason: its id in the operator's catalogue, which the ban list writes on each ban and a
	// notice gives.
	Why string
	// Steps are what the plan does, in order.
	Steps []Step
}

// ParsePlan reads raw, one JSON object, as a plan, strictly: {"ticket", "why", "steps"}, each given. The ticket is a
// ticket number as cases.TicketNumber writes it, the reason a reason id the ban list writes, and the steps one or
// more, each as ParseStep reads it, with a move, if any, last. A refusal is a strict.Errors, each at its path, as in
// $.steps[2].bans[0].value.
func ParsePlan(raw []byte) (Plan, error) {
	var wire wirePlan
	if err := strict.Decode(raw, &wire); err != nil {
		return Plan{}, err
	}
	var refusals strict.Collector
	wire.check(&refusals)
	if err := refusals.Err(); err != nil {
		return Plan{}, err
	}
	return Plan{Ticket: *wire.Ticket, Why: *wire.Why, Steps: *wire.Steps}, nil
}

// MarshalJSON writes the plan as ParsePlan reads it. It refuses, with ParsePlan's strict.Errors, a plan ParsePlan
// would refuse, so an executor never journals a plan it can't read back.
func (p Plan) MarshalJSON() ([]byte, error) {
	wire := wirePlan{Ticket: present(p.Ticket), Why: present(p.Why)}
	if p.Steps != nil {
		wire.Steps = &p.Steps
	}
	var refusals strict.Collector
	wire.check(&refusals)
	if err := refusals.Err(); err != nil {
		return nil, err
	}
	return json.Marshal(wire)
}

// validate is ParsePlan's refusal of the plan, or nil: the check a planner makes of the plan it made.
func (p Plan) validate() error {
	wire := wirePlan{Ticket: present(p.Ticket), Why: present(p.Why), Steps: &p.Steps}
	var refusals strict.Collector
	wire.check(&refusals)
	return refusals.Err()
}

// UnmarshalJSON reads raw as ParsePlan does, so no decoder takes a plan ParsePlan refuses.
func (p *Plan) UnmarshalJSON(raw []byte) error {
	parsed, err := ParsePlan(raw)
	if err != nil {
		return err
	}
	*p = parsed
	return nil
}

// wirePlan is a plan as its JSON holds it: a key left out, or given as null, stays nil.
type wirePlan struct {
	Ticket *string `json:"ticket,omitempty"`
	Why    *string `json:"why,omitempty"`
	Steps  *[]Step `json:"steps,omitempty"`
}

// check refuses what the plan breaks, at each value's path: its ticket, its reason, each step, and a move before the
// last step.
func (w wirePlan) check(refusals *strict.Collector) {
	switch {
	case w.Ticket == nil:
		refusals.Refuse("$.ticket", NoValue)
	case !isTicketNumber(*w.Ticket):
		refusals.Refuse("$.ticket", cases.NotATicketNumber)
	}
	switch {
	case w.Why == nil:
		refusals.Refuse("$.why", NoValue)
	case !isWhy(*w.Why):
		refusals.Refuse("$.why", BadWhy)
	}
	if w.Steps == nil || len(*w.Steps) == 0 {
		refusals.Refuse("$.steps", NoValue)
		return
	}
	last := len(*w.Steps) - 1
	for index, step := range *w.Steps {
		if refusals.IsFull() {
			return
		}
		path := "$.steps[" + strconv.Itoa(index) + "]"
		wireStepOf(step).check(refusals, path)
		if step.Kind == KindMove && index != last {
			refusals.Refuse(path, MoveNotLast)
		}
	}
}

// isWhy reports whether text is a reason id the ban list writes on a ban: it asks the ban list itself (package bans).
func isWhy(text string) bool {
	entry := bans.Entry{Subject: bans.Key, Value: zeroKey, Why: text, Ticket: "plans", At: time.Unix(1, 0)}
	_, err := bans.Parse(nil).Append(entry)
	return err == nil
}

// zeroKey is a key the ban list takes, 64 zeros, which isWhy bans to ask whether it takes a reason.
const zeroKey = "0000000000000000000000000000000000000000000000000000000000000000"

// planFor is the plan for a decision on c, with no steps yet: its ticket and its reason. It refuses an instance a
// plan can't be made for, a case with no ID and one whose reason isn't a reason id the ban list writes.
func planFor(c cases.Case, in Instance) (Plan, error) {
	if err := in.check(); err != nil {
		return Plan{}, err
	}
	if c.ID == "" {
		return Plan{}, ErrNoID
	}
	if !isWhy(c.Reason) {
		return Plan{}, ErrWhy
	}
	return Plan{Ticket: cases.TicketNumberOf(c.ID).String(), Why: c.Reason}, nil
}

// finished is plan with its steps: those the instance runs, in their order, each with lists of its own, so changing
// what a planner was given, or one step, changes no step of the plan; and refused as ParsePlan would refuse it.
func finished(plan Plan, in Instance, steps []Step) (Plan, error) {
	for _, step := range in.only(steps) {
		plan.Steps = append(plan.Steps, step.clone())
	}
	if err := plan.validate(); err != nil {
		return Plan{}, err
	}
	return plan, nil
}

// union is the values of lists, each once, in the order they first come, as a list of its own; nil for none, so a
// step never gives an empty list.
func union(lists ...[]string) []string {
	var joined []string
	for _, list := range lists {
		for _, value := range list {
			if !slices.Contains(joined, value) {
				joined = append(joined, value)
			}
		}
	}
	return joined
}

// notices are the steps that tell a decision's outcome: to the author, when their key is known, and to the case's
// reporter, when they left a way to reach them.
func notices(c cases.Case, author string, outcome Outcome) []Step {
	var steps []Step
	if author != "" {
		steps = append(steps, Step{Kind: KindNotifyAuthor, Outcome: outcome, Keys: []string{author}})
	}
	if c.Reporter != "" {
		steps = append(steps, Step{Kind: KindNotifyReporter, Outcome: outcome})
	}
	return steps
}
