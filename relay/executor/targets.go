package executor

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/noidme-git/NamusKit/relay/banfile"
	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/control"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/plans"
)

// Targets are the services a plan's steps act on, each step on those its kind needs. A step whose targets aren't
// given makes its plan refused (ErrNoTarget), so an instance gives the targets of the steps its plans hold: a plan
// leaves out the steps for a module the instance doesn't run.
//
// A target that fails returns an error, and the executor runs the step again after a wait. When trying again can't
// mend the failure, as for an event the hold store no longer holds, the target's error wraps ErrFinal, and the step's
// run ends there, failed: so an adapter wraps in ErrFinal each answer of its service's that won't change.
type Targets struct {
	// Relay is the relay's own store, which delete-events deletes from and import imports into: Strfry, for a relay
	// that runs strfry.
	Relay Relay
	// Reader reads the relay's own store: hold copies events from it, and import reads back what it imported.
	Reader Reader
	// Holds is the write policy's hold store, which hold copies events into, import takes them from and release
	// drops them from.
	Holds HoldStore
	// Bans is the relay's ban list, which deny appends bans to and undeny lifts of them: a writer of its file, which
	// the policy, the gate, the blob server and search read.
	Bans *banfile.Writer
	// Blobs is the blob server, which delete-blobs deletes blobs from by hash: a control.Client of its socket.
	Blobs contract.BlobRemover
	// Owners is the blob server's record of which keys own each blob, in which delete-blobs ends a key's ownership.
	Owners BlobOwners
	// Cache is the cache in front of the blob server, which purge-cache purges links from.
	Cache contract.CachePurger
	// Search is the search relay, which evict evicts from: a control.Client of its socket.
	Search contract.Evicter
	// Cases is the case journal a move moves the plan's case in.
	Cases *casejournal.Store
	// Runners run the steps whose targets the operator's wiring makes, one for each kind: seal, forget, label,
	// unlabel, notify-author and notify-reporter.
	//
	// Bound: fixed, the operator's wiring, one for each kind.
	Runners map[plans.Kind]Runner
}

// Relay is the relay's own store, as the executor changes it beside the relay, where its operator alone may.
type Relay interface {
	// Delete deletes every event filter takes from the store. It's idempotent: deleting what the store doesn't hold,
	// or deleted before, is no error. It refuses, deleting nothing, a filter that names no event, no author and no
	// tag's value, which would take every author's events of its kinds or dates (ErrUnbounded, wrapped in ErrFinal).
	// It returns an error when it can't, as when ctx ends first; then the executor runs its step again later. Its
	// errors name what failed, never a value the filter names.
	Delete(ctx context.Context, filter nostr.Filter) error
	// Import adds to the store the event raw holds, the JSON of one event as its author signed it, byte for byte as
	// it's given. Importing an event the store holds already is no error. Its errors name what failed, never a value
	// the event holds.
	Import(ctx context.Context, raw []byte) error
}

// Reader reads the relay's own store, as the hold and import steps read it.
type Reader interface {
	// Read returns the events the store holds of ids, each by its ID, with its JSON as the store gives it; an ID it
	// doesn't hold has none. It returns an error when it can't read, as when ctx ends first; then the executor runs
	// its step again later. Its errors name what failed, never a value.
	Read(ctx context.Context, ids []string) (map[string][]byte, error)
}

// HoldStore is the write policy's hold store, where events held for review wait, byte for byte, for a decision, as
// the hold, import and release steps change it. Each method returns an error when it can't do what it says, as when
// ctx ends first; then the executor runs its step again later. Its errors name what failed, never a value.
type HoldStore interface {
	// Hold keeps raw, the JSON of the event id as the relay's store gives it, held for review for why, the plan's
	// reason, unless it holds an event by id already.
	Hold(ctx context.Context, id string, raw []byte, why string) error
	// Approve records that a moderator approved the event held by id, so the write policy lets it through as it's
	// imported (P-17), and returns its JSON exactly as the store keeps it. Asked again, it gives it again, until the
	// relay has taken it. For an ID the store holds no event by, as one that lapsed at its expiry, that a newer
	// version replaced, that a moderator refused or that the relay has taken, it returns an error that wraps ErrFinal,
	// since trying again can't mend it.
	Approve(ctx context.Context, id string) ([]byte, error)
	// Release drops the event held by id from the store. It's idempotent: releasing an event the store doesn't hold,
	// or released before, is no error.
	Release(ctx context.Context, id string) error
}

// BlobOwners is the blob server's record of which keys own each blob, as a delete-blobs step that names keys changes
// it, for a key that vanishes: contract.BlobRemover takes a blob out of service whoever owns it, and has no op for
// one key's ownership.
type BlobOwners interface {
	// Disown ends key's ownership of every blob it uploaded at or before until, or of every blob it owns for a zero
	// until, and deletes each blob no key owns then. It's idempotent: disowning what key doesn't own, or disowned
	// before, is no error. It returns an error when it can't, as when ctx ends first; then the executor runs its step
	// again later. Its errors name what failed, never the key.
	Disown(ctx context.Context, key string, until time.Time) error
}

// Runner runs the steps of one kind whose target the operator's wiring makes: sealing evidence into the evidence
// store, making a module forget a key, publishing or withdrawing the operator's labels, or telling an author or a
// reporter the outcome.
type Runner interface {
	// Run does step, of plan, which first started at started, as the executor's journal keeps it, to the second: the
	// same on every try, those after a failure or a stop too, so what a runner dates by it, such as a notice, is the
	// same each time. It's idempotent, so a second run of a step already done changes nothing and succeeds. It
	// returns an error when it can't, as when ctx ends first; then the executor runs it again later, unless the error
	// wraps ErrFinal, as Targets says. Its errors name what failed, never a value the step names, as the executor
	// logs them.
	Run(ctx context.Context, plan plans.Plan, step plans.Step, started time.Time) error
}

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

// canMove refuses plan when it ends with a move its case can't make from where it stands (ErrStale), or the case
// journal doesn't have its case (casejournal.ErrNoCase). A plan that moves nothing runs wherever its case stands.
func (t Targets) canMove(plan plans.Plan) error {
	last := plan.Steps[len(plan.Steps)-1]
	if last.Kind != plans.KindMove {
		return nil
	}
	file, err := t.fileOf(plan)
	if err != nil {
		return err
	}
	if !cases.CanMove(file.Case.State(), last.To) {
		return fmt.Errorf("%w: %w", ErrStale, cases.NotAMove)
	}
	return nil
}

// has reports whether the targets give what step acts on: for a delete-blobs step, the blob server for the blobs it
// names and the record of owners for the keys.
func (t Targets) has(step plans.Step) bool {
	switch step.Kind {
	case plans.KindDeny, plans.KindUndeny:
		return t.Bans != nil
	case plans.KindHold:
		return t.Reader != nil && t.Holds != nil
	case plans.KindImport:
		return t.Reader != nil && t.Holds != nil && t.Relay != nil
	case plans.KindRelease:
		return t.Holds != nil
	case plans.KindDeleteEvents:
		return t.Relay != nil
	case plans.KindDeleteBlobs:
		return (len(step.Blobs) == 0 || t.Blobs != nil) && (len(step.Keys) == 0 || t.Owners != nil)
	case plans.KindPurgeCache:
		return t.Cache != nil
	case plans.KindEvict:
		return t.Search != nil
	case plans.KindMove:
		return t.Cases != nil
	}
	return isRunnerKind(step.Kind) && t.Runners[step.Kind] != nil
}

// run does r's step at index, at the time at, on the targets its kind acts on.
func (t Targets) run(ctx context.Context, at time.Time, r *run, index int) error {
	plan, step := r.plan, r.plan.Steps[index]
	switch step.Kind {
	case plans.KindDeny, plans.KindUndeny:
		return t.Bans.Append(entries(at, plan, step)...)
	case plans.KindHold:
		return t.hold(ctx, plan, step)
	case plans.KindImport:
		return t.importHeld(ctx, step)
	case plans.KindRelease:
		return t.release(ctx, step)
	case plans.KindDeleteEvents:
		return t.deleteEvents(ctx, step)
	case plans.KindDeleteBlobs:
		return t.deleteBlobs(ctx, step)
	case plans.KindPurgeCache:
		return t.Cache.Purge(ctx, step.URLs)
	case plans.KindEvict:
		return evict(ctx, t.Search, contract.Eviction{IDs: step.Events, Addresses: step.Addresses, Keys: step.Keys,
			Hashes: step.Blobs})
	case plans.KindMove:
		return t.move(plan, step.To, r.actor())
	}
	return t.Runners[step.Kind].Run(ctx, plan, step, r.times[index].Started)
}

// entries are the ban list's entries a deny or undeny step of plan makes at the time at: a ban of each value it
// names, or a lift, with the plan's reason and ticket, each dated at, but a vanished ban dated when its key vanished.
func entries(at time.Time, plan plans.Plan, step plans.Step) []bans.Entry {
	made := make([]bans.Entry, 0, len(step.Bans))
	for _, ban := range step.Bans {
		entry := bans.Entry{Subject: ban.Type, Value: ban.Value, Lift: step.Kind == plans.KindUndeny, Why: plan.Why,
			Ticket: plan.Ticket, At: at}
		if !ban.At.IsZero() {
			entry.At = ban.At
		}
		made = append(made, entry)
	}
	return made
}

// hold copies the events a hold step names from the relay's store into the hold store, each its JSON as the store
// gives it, held for the plan's reason. An event the store doesn't hold, as one its author deleted, has nothing to
// hold.
func (t Targets) hold(ctx context.Context, plan plans.Plan, step plans.Step) error {
	found, err := t.Reader.Read(ctx, step.Events)
	if err != nil {
		return err
	}
	for _, id := range step.Events {
		raw, stored := found[id]
		if !stored {
			continue
		}
		if err := t.Holds.Hold(ctx, id, raw, plan.Why); err != nil {
			return err
		}
	}
	return nil
}

// importHeld imports into the relay's store each event an import step names that the store doesn't hold, as the
// hold store gives it once it has approved it, then reads them back. It returns ErrNotImported while the store
// doesn't hold every one, so the step runs again and the release after it waits: the hold store keeps an event until
// the relay has it.
func (t Targets) importHeld(ctx context.Context, step plans.Step) error {
	found, err := t.Reader.Read(ctx, step.Events)
	if err != nil {
		return err
	}
	for _, id := range step.Events {
		if _, stored := found[id]; stored {
			continue
		}
		raw, err := t.Holds.Approve(ctx, id)
		if err != nil {
			return err
		}
		if err := t.Relay.Import(ctx, raw); err != nil {
			return err
		}
	}
	if found, err = t.Reader.Read(ctx, step.Events); err != nil {
		return err
	}
	for _, id := range step.Events {
		if _, stored := found[id]; !stored {
			return ErrNotImported
		}
	}
	return nil
}

// release drops each event a release step names from the hold store.
func (t Targets) release(ctx context.Context, step plans.Step) error {
	for _, id := range step.Events {
		if err := t.Holds.Release(ctx, id); err != nil {
			return err
		}
	}
	return nil
}

// deleteEvents deletes from the relay what a delete-events step names, a filter at a time, as the step's Filters
// select it: its events by ID; each address's every version; every event by its keys; and every gift wrap tagged to
// its keys for wraps; those by and to a key dated at or before its until, when it gives one.
func (t Targets) deleteEvents(ctx context.Context, step plans.Step) error {
	filters, err := step.Filters()
	if err != nil {
		return err
	}
	for _, filter := range filters {
		if err := t.Relay.Delete(ctx, filter); err != nil {
			return err
		}
	}
	return nil
}

// deleteBlobs deletes from the blob server what a delete-blobs step names: each blob by its hash, whoever owns it,
// then each key's ownership of the blobs it uploaded, at or before the step's until when it gives one.
func (t Targets) deleteBlobs(ctx context.Context, step plans.Step) error {
	for _, hash := range step.Blobs {
		if err := t.Blobs.DeleteBlob(ctx, hash); err != nil {
			return err
		}
	}
	for _, key := range step.Keys {
		if err := t.Owners.Disown(ctx, key, step.Until); err != nil {
			return err
		}
	}
	return nil
}

// evict evicts e from search, in parts while search's client finds it too long for a control line (control.TooLong),
// which control.Client leaves its caller to split: in halves, and each half again while it's too long. One value too
// long for a line fails for good.
func evict(ctx context.Context, search contract.Evicter, e contract.Eviction) error {
	err := search.Evict(ctx, e)
	if !errors.Is(err, control.TooLong) {
		return err
	}
	first, second, split := halve(e)
	if !split {
		return final(err)
	}
	if err := evict(ctx, search, first); err != nil {
		return err
	}
	return evict(ctx, search, second)
}

// halve splits e in two: the first half of its values, taken in the order IDs, addresses, keys and hashes, and the
// rest. It returns false for an eviction of one value, which doesn't split.
func halve(e contract.Eviction) (first, second contract.Eviction, split bool) {
	lists := [][]string{e.IDs, e.Addresses, e.Keys, e.Hashes}
	total := len(e.IDs) + len(e.Addresses) + len(e.Keys) + len(e.Hashes)
	if total < 2 {
		return e, contract.Eviction{}, false
	}
	var halves [2][4][]string
	left := total / 2
	for index, list := range lists {
		cut := min(left, len(list))
		halves[0][index], halves[1][index] = list[:cut], list[cut:]
		left -= cut
	}
	eviction := func(lists [4][]string) contract.Eviction {
		return contract.Eviction{IDs: lists[0], Addresses: lists[1], Keys: lists[2], Hashes: lists[3]}
	}
	return eviction(halves[0]), eviction(halves[1]), true
}

// move moves plan's case to the state to in the case journal, by by; a case that stands there already was moved
// before, and isn't moved again. A case the journal doesn't have (casejournal.ErrNoCase), and a move the case's
// states don't allow from where it stands, as when it was closed meanwhile (cases.NotAMove), fail for good.
func (t Targets) move(plan plans.Plan, to cases.State, by casejournal.Actor) error {
	file, err := t.fileOf(plan)
	if err != nil {
		return final(err)
	}
	if file.Case.State() == to {
		return nil
	}
	_, err = t.Cases.Apply(file.Number, casejournal.Move(to), by)
	if errors.Is(err, cases.NotAMove) || errors.Is(err, casejournal.ErrNoCase) {
		return final(err)
	}
	return err
}

// fileOf is the file of plan's case in the case journal, or casejournal.ErrNoCase when it doesn't have the case.
func (t Targets) fileOf(plan plans.Plan) (casejournal.CaseFile, error) {
	number, err := cases.ParseTicketNumber(plan.Ticket)
	if err != nil {
		return casejournal.CaseFile{}, err
	}
	file, found := t.Cases.Get(number)
	if !found {
		return casejournal.CaseFile{}, casejournal.ErrNoCase
	}
	return file, nil
}

// isRunnerKind reports whether the executor gives steps of kind to a Runner: seal, forget, label, unlabel,
// notify-author and notify-reporter.
func isRunnerKind(kind plans.Kind) bool {
	switch kind {
	case plans.KindSeal, plans.KindForget, plans.KindLabel, plans.KindUnlabel, plans.KindNotifyAuthor,
		plans.KindNotifyReporter:
		return true
	}
	return false
}
