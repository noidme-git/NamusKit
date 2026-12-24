package holds

import (
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/plans"
)

// Error is a refusal of the holds'. It names the rule, never the value.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

// What the holds refuse.
const (
	// ErrRule is a rule with no name to journal its holds by, or whose name or queue isn't one.
	ErrRule Error = "holds: a rule with no name to journal, or whose name or queue isn't one"
)

// Hold is an automatic hold of a case's subject: the rule that made it, the staff queue its case goes to, and the
// plan that carries it out. It's what the moderation service journals of the hold, as its JSON, {"rule", "queue",
// "plan"}, with the queue left out for the general one, so the journal tells which rule held each case.
type Hold struct {
	// Rule is the name of the rule that made the hold.
	Rule string `json:"rule"`
	// Queue is the staff queue the held case goes to; empty for the general queue.
	Queue string `json:"queue,omitempty"`
	// Plan is what the hold does, step by step (package plans).
	Plan plans.Plan `json:"plan"`
}

// Hold is the rule's hold of c's subject, on the instance in, given what the operator's tools found of it before
// planning: its live events, by ID, and the photos they name. Its plan, plans.Hold's, bans the events from being
// served, then keeps them in the hold store and deletes them from the relay, so the subject is hidden at once; when
// the rule quarantines, it bans the photos' hashes too and purges their links from the cache, and otherwise leaves
// them be; it labels the events held when the instance labels holds; and it moves the case to held, last. It sends
// no notice: the moderation service acknowledges the case before the plan's move runs.
//
// The hold never lapses: none of its bans ends on its own, and only a person's decision ends it (package plans): an
// approval lifts its bans, its photos' too, and puts the events back; a takedown, given each photo the hold
// quarantined marked plans.Photo.Quarantined, removes the events and those photos, whatever else names them.
//
// It refuses a rule with no name, or whose name or queue isn't one (ErrRule), and whatever plans.Hold refuses, such
// as no events (plans.ErrNoEvents) and an instance with no hold store (plans.ErrNoHoldStore).
func (r Rule) Hold(c cases.Case, events []string, photos []plans.Photo, in plans.Instance) (Hold, error) {
	if !isRuleName(r.Name) || r.Queue != "" && !isPlainName(r.Queue) {
		return Hold{}, ErrRule
	}
	held := plans.Hold{Case: c, Events: events}
	if r.Quarantine {
		held.Photos = photos
	}
	plan, err := held.Plan(in)
	if err != nil {
		return Hold{}, err
	}
	return Hold{Rule: r.Name, Queue: r.Queue, Plan: plan}, nil
}
