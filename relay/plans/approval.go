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
	// Photos are the photos the held events name, quarantined with them: each banned by hash, whatever else names
	// it, so the blob server serves it to no one, and its links purged from the cache in front of the blob server.
	// A ban keeps no bytes: keeping them for the case is the blob server's. None for a hold that quarantines nothing.
	Photos []Photo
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
	// Photos are the photos the events' hold quarantined, those a takedown of the case would mark Quarantined: their
	// bans are lifted, so the blob server serves them again. A lift ends a hash's ban whichever case wrote it, since
	// the ban list keeps one state per value, so the caller leaves out a photo another case still bans: one another
	// open case's hold quarantined too, or a takedown removed; as a takedown keeps a photo another live event names
	// (NamedElsewhere).
	Photos []Photo
}

// Plan is the hold's plan on the instance in:
//
//  1. deny: a held ban of each event, then a ban of each photo's hash, first, so the gate and the blob server stop
//     serving them at once;
//  2. hold: copy the events into the hold store, byte for byte;
//  3. delete-events: delete them from the relay;
//  4. purge-cache: purge the photos' links, when the instance runs a cache;
//  5. label: label the events held, by their IDs alone, when the instance labels holds;
//  6. move: the case is held.
//
// It refuses an instance that runs no write policy, which keeps the hold store (ErrNoHoldStore): there, the deletion
// would lose the events. It refuses too a case with no ID or a reason the ban list can't write, no events
// (ErrNoEvents), an ID, a hash or a link that isn't one (ErrValue), a photo given twice (ErrPhoto), and a photo with
// no link on an instance whose cache would go on serving it (ErrNoLink).
func (h Hold) Plan(in Instance) (Plan, error) {
	plan, err := heldPlanFor(h.Case, h.Events, h.Photos, in)
	if err != nil {
		return Plan{}, err
	}
	if in.runs(ModuleCache) && slices.ContainsFunc(h.Photos, func(photo Photo) bool { return len(photo.URLs) == 0 }) {
		return Plan{}, ErrNoLink
	}
	var links []string
	for _, photo := range h.Photos {
		links = append(links, photo.URLs...)
	}
	steps := []Step{{Kind: KindDeny, Bans: heldBans(h.Events, h.Photos)}, {Kind: KindHold, Events: h.Events},
		{Kind: KindDeleteEvents, Events: h.Events}}
	if len(links) > 0 {
		steps = append(steps, Step{Kind: KindPurgeCache, URLs: links})
	}
	if in.Labels.Holds {
		steps = append(steps, Step{Kind: KindLabel, Label: LabelHeld, Namespace: in.Labels.Namespace,
			Events: h.Events})
	}
	return finished(plan, in, append(steps, Step{Kind: KindMove, To: cases.Held}))
}

// Plan is the approval's plan on the instance in, which undoes a Hold's, step for step:
//
//  1. undeny: lift each event's held ban, and each quarantined photo's, first, so the relay's write policy doesn't
//     refuse the import;
//  2. import: put the held events into the relay, byte for byte as the hold store keeps them;
//  3. release: drop them from the hold store, once they're in the relay;
//  4. unlabel: withdraw their held label, when the instance labels holds;
//  5. notify-author and notify-reporter: tell the author, when known, and the reporter, when the case has one, that
//     they were approved;
//  6. move: the case is decided.
//
// It publishes no label: the held events weren't public, and the instance's public labels say only removed, held or
// warning. It refuses an instance that runs no write policy, which keeps the hold store (ErrNoHoldStore); a case with
// no ID or a reason the ban list can't write; no events (ErrNoEvents); an ID or a hash that isn't one (ErrValue); a
// photo given twice (ErrPhoto); and an author who isn't a key (ErrAuthor).
func (a Approval) Plan(in Instance) (Plan, error) {
	plan, err := heldPlanFor(a.Case, a.Events, a.Photos, in)
	if err != nil {
		return Plan{}, err
	}
	if a.Author != "" && !isHex64(a.Author) {
		return Plan{}, ErrAuthor
	}
	steps := []Step{{Kind: KindUndeny, Bans: heldBans(a.Events, a.Photos)}, {Kind: KindImport, Events: a.Events},
		{Kind: KindRelease, Events: a.Events}}
	if in.Labels.Holds {
		steps = append(steps, Step{Kind: KindUnlabel, Label: LabelHeld, Namespace: in.Labels.Namespace,
			Events: a.Events})
	}
	steps = append(steps, notices(a.Case, a.Author, OutcomeApproved)...)
	return finished(plan, in, append(steps, Step{Kind: KindMove, To: cases.Decided}))
}

// heldPlanFor is the plan for a hold or an approval of events, and the photos quarantined with them, on c, with no
// steps yet. It refuses what planFor refuses, an instance with no hold store, no events, an ID that isn't one, and
// what checkPhotos refuses of the photos.
func heldPlanFor(c cases.Case, events []string, photos []Photo, in Instance) (Plan, error) {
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
	return plan, checkPhotos(photos)
}

// heldBans are the held bans of events, then the bans of the quarantined photos' hashes.
func heldBans(events []string, photos []Photo) []Ban {
	held := make([]Ban, 0, len(events)+len(photos))
	for _, id := range events {
		held = append(held, Ban{Type: bans.Held, Value: id})
	}
	for _, photo := range photos {
		held = append(held, Ban{Type: bans.Hash, Value: photo.Hash})
	}
	return held
}
