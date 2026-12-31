package main

import (
	"context"
	"errors"
	"slices"
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/executor"
	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/rights"
	"github.com/noidme-git/NamusKit/relay/sealed"
	"github.com/noidme-git/NamusKit/relay/staff"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// The folder the worker keeps its record of the staff's orders in, inside its moderation module's data folder, and
// the record's file.
const (
	staffFolder = "staff"
	ordersFile  = "orders.journal"
)

// What the desk refuses an order with, in the words a member reads, beside the words of the relay's own packages.
// Each says what's wrong, never with what.
const (
	noCase        strict.Problem = "no case has the ticket number"
	notHeld       strict.Problem = "not a case held for review: approve and reject decide what a hold keeps"
	noHold        strict.Problem = "a held case with no hold the worker ran on record: there's nothing of it to put back"
	heldCase      strict.Problem = "a case held for review: approve or reject decides it"
	notAwaiting   strict.Problem = "not a case awaiting a decision: one acknowledged, held or under review"
	notCatalogued strict.Problem = "not a reason the operator's catalogue gives"
	notEvidence   strict.Problem = "not a reference the case holds as evidence"
	busy          strict.Problem = "a plan for the case runs already: show the case, and give the order once it's done"
	movedOn       strict.Problem = "the case moved on while its plan was made: show the case, and order again if need be"
	noTarget      strict.Problem = "a plan needing a service the worker has no way to reach yet: nothing of it ran"
	failedStep    strict.Problem = "a step of the plan failed for good: show the case to see which"
	notReadable   strict.Problem = "a record the order needs that the worker has no way to read yet: nothing was deleted"
)

// planBook runs the plans of the staff's decisions, and keeps the record of the runs: the operator's executor.
type planBook interface {
	// RunBy runs plan, which by, a member of staff, ordered, to its end, as the executor's RunBy does: the case
	// journal records its move, the decision, as theirs.
	RunBy(ctx context.Context, plan plans.Plan, by casejournal.Actor) error
	// Times gives the runs of the case numbered n, the first first, each with when its steps started, and were done
	// or failed.
	Times(n cases.TicketNumber) ([]executor.RunTimes, error)
}

// vanisher carries out requests to vanish (NIP-62): the worker's rights.
type vanisher interface {
	// Vanish carries out request, and gives the ticket number of its case.
	Vanish(ctx context.Context, request nostr.Event) (cases.TicketNumber, error)
}

// order is one order a member of staff gave on the staff channel, as the worker's record of them keeps it, written
// before the worker carries it out, whether or not it then can: when, by whom, what, and on which case. It holds no
// value a ban names, nothing a case was given, and no event but a request to vanish, by its ID.
type order struct {
	At        int64        `json:"at"`
	By        string       `json:"by"`
	Op        staff.Op     `json:"op"`
	Ticket    string       `json:"ticket,omitempty"`
	Why       string       `json:"why,omitempty"`
	BanAuthor bool         `json:"banAuthor,omitempty"`
	Ban       bans.Subject `json:"ban,omitempty"`
	To        cases.State  `json:"to,omitempty"`
	Queue     *string      `json:"queue,omitempty"`
	Ref       string       `json:"ref,omitempty"`
	Request   string       `json:"request,omitempty"`
}

// desk carries out the orders the operator's staff give on the staff channel (staff.Desk), on the worker's stores:
// it reads the queue and the cases from the case journal, plans each decision with package plans from what the
// stores say of its case, and runs the plan on the executor; it moves and refers cases in the case journal, by the
// member who orders it; it gives requests to vanish to the worker's rights; and it reads evidence from the sealed
// store, which records each read, by the member, for the case. It records each order it's given in the record of
// orders before it carries it out, and counts it, done or failed.
type desk struct {
	cases    *casejournal.Store
	plans    planBook
	rights   vanisher
	material *sealed.Store
	bans     func() *bans.List // the relay's ban list as it stands
	stored   follow.Source     // reads the relay's stored events
	instance plans.Instance
	reasons  []string // the reasons the operator's catalogue gives, by ID
	orders   *journal.Journal[order]
	// work is the worker's own context, which plans run on, so a session that ends cuts no plan short: it ends as the
	// worker stops. runs counts the plans running, which the staff channel waits for before the stores close.
	work  context.Context
	runs  *sync.WaitGroup
	now   func() time.Time
	tally tally
}

// deskOn is the worker's desk for the staff's orders, on its stores, its plans run on work, the worker's own
// context, each counted in runs, which its caller waits for before the stores close.
func (o *opened) deskOn(work context.Context, runs *sync.WaitGroup) *desk {
	return &desk{cases: o.book, plans: o.executor, rights: o.rights, material: o.material, bans: o.bans.List,
		stored: o.worker.stored, instance: o.worker.instance, reasons: o.reasons, orders: o.orders, work: work,
		runs: runs, now: o.worker.clock.Now, tally: o.worker.tally}
}

// Queue gives the cases q matches that await a decision, the soonest due first, each by its ticket number and its
// subject's type alone. It reads nothing but the case journal, and records nothing.
func (d *desk) Queue(ctx context.Context, _ string, q staff.Query) ([]staff.Queued, error) {
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	var queue []staff.Queued
	for _, file := range d.cases.Queue(casejournal.Query{State: q.State, Class: q.Class, Queues: q.Queues}) {
		c := file.Case
		queue = append(queue, staff.Queued{Ticket: file.Number, Kind: c.Kind, State: c.State(), Subject: c.Subject.Type,
			Reason: c.Reason, Class: c.Class, Opened: seconds(c.Opened()), Promise: file.PromiseDue.Promise,
			Due: seconds(file.PromiseDue.Due), Queue: file.Queue})
	}
	return queue, nil
}

// Show gives the case numbered n in full, with the plans run for it, as the executor records them. It records
// nothing.
func (d *desk) Show(ctx context.Context, _ string, n cases.TicketNumber) (staff.CaseView, error) {
	view, err := d.show(ctx, n)
	return view, wordsOf(err)
}

// show is Show, with its errors as they come.
func (d *desk) show(ctx context.Context, n cases.TicketNumber) (staff.CaseView, error) {
	if err := ctx.Err(); err != nil {
		return staff.CaseView{}, err
	}
	file, err := d.find(n)
	if err != nil {
		return staff.CaseView{}, err
	}
	runs, err := d.plans.Times(n)
	if err != nil {
		return staff.CaseView{}, err
	}
	c := file.Case
	view := staff.CaseView{Ticket: n, Kind: c.Kind, Reason: c.Reason, Class: c.Class, Reporter: c.Reporter != "",
		Evidence: slices.Clone(c.Evidence), Due: staff.Due{Acknowledge: seconds(c.Due.Acknowledge),
			Resolve: seconds(c.Due.Resolve)}, Shredded: seconds(file.Shredded), Queue: file.Queue,
		Traces: staff.Traces{Owners: slices.Clone(file.Traces.Owners), Devices: slices.Clone(file.Traces.Devices),
			Blobs: slices.Clone(file.Traces.Blobs)}}
	if c.Subject.Type != "" {
		view.Subject = staff.Subject{Type: c.Subject.Type, Value: c.Subject.Value}
	}
	for _, step := range c.Trail {
		view.Trail = append(view.Trail, staff.TrailStep{State: step.State, At: seconds(step.At)})
	}
	for _, run := range runs {
		shown := staff.Run{Number: run.Number, Why: run.Plan.Why}
		for index, step := range run.Plan.Steps {
			times := executor.StepTimes{}
			if index < len(run.Steps) {
				times = run.Steps[index]
			}
			shown.Steps = append(shown.Steps, staff.RunStep{Kind: step.Kind, Started: seconds(times.Started),
				Done: seconds(times.Done), Failed: seconds(times.Failed)})
		}
		view.Runs = append(view.Runs, shown)
	}
	return view, nil
}

// Approve puts back the events held for the case numbered n, which must stand held, from the hold the executor ran
// for it: their held bans lifted, and the bans of the photos the hold quarantined that no other case bans now, which
// a lift would end for that case too; the events imported as their authors signed them and released from the hold
// store; their author and the reporter told; and the case decided.
func (d *desk) Approve(ctx context.Context, by string, n cases.TicketNumber) error {
	return d.outcome(d.approve(ctx, by, n))
}

// approve is Approve, with its errors as they come.
func (d *desk) approve(ctx context.Context, by string, n cases.TicketNumber) error {
	if err := d.record(order{By: by, Op: staff.OpApprove, Ticket: n.String()}); err != nil {
		return err
	}
	file, err := d.find(n)
	if err != nil {
		return err
	}
	if file.Case.State() != cases.Held {
		return notHeld
	}
	held, err := d.lastHold(n)
	if err != nil {
		return err
	}
	author, _, err := d.subjectOf(ctx, file)
	if err != nil {
		return err
	}
	plan, err := plans.Approval{Case: file.Case, Events: held.events, Author: author,
		Photos: d.liftable(held.photos, n)}.Plan(d.instance)
	if err != nil {
		return err
	}
	return d.run(ctx, by, plan)
}

// Reject refuses the events held for the case numbered n, which must stand held, for why, a reason the operator's
// catalogue gives: it takes down what the case is about, as Takedown does, the held events among it.
func (d *desk) Reject(ctx context.Context, by string, n cases.TicketNumber, why string) error {
	return d.outcome(d.takedown(ctx, order{By: by, Op: staff.OpReject, Ticket: n.String(), Why: why}, n))
}

// Takedown takes down what the case numbered n is about, for why, a reason the operator's catalogue gives, which the
// order needs: its value banned, and its address's, with its author's key when banAuthor says so; what goes sealed
// for the case, deleted from the relay, released from the hold store when the case stands held, evicted from search
// and labelled; its author and the reporter told; and the case decided. The case must await a decision:
// acknowledged, held or under review.
func (d *desk) Takedown(ctx context.Context, by string, n cases.TicketNumber, why string, banAuthor bool) error {
	return d.outcome(d.takedown(ctx, order{By: by, Op: staff.OpTakedown, Ticket: n.String(), Why: why,
		BanAuthor: banAuthor}, n))
}

// takedown carries out o, a rejection or a takedown of the case numbered n, with its errors as they come.
func (d *desk) takedown(ctx context.Context, o order, n cases.TicketNumber) error {
	if err := d.record(o); err != nil {
		return err
	}
	file, err := d.find(n)
	if err != nil {
		return err
	}
	state := file.Case.State()
	switch {
	case o.Op == staff.OpReject && state != cases.Held:
		return notHeld
	case !cases.CanMove(state, cases.Decided):
		return notAwaiting
	}
	if !slices.Contains(d.reasons, o.Why) {
		return notCatalogued
	}
	decided := file.Case
	decided.Reason = o.Why // the decision's reason, which a ban and a notice give
	author, address, err := d.subjectOf(ctx, file)
	if err != nil {
		return err
	}
	takedown := plans.Takedown{Case: decided, Author: author, Address: address, BanAuthor: o.BanAuthor}
	if state == cases.Held {
		held, err := d.lastHold(n)
		if err != nil {
			return err
		}
		takedown.Held = held.events
	}
	plan, err := takedown.Plan(d.instance)
	if err != nil {
		return err
	}
	return d.run(ctx, o.By, plan)
}

// Ban bans ban's value for the case numbered n, for why, a reason the operator's catalogue gives, which the order
// needs: a plan of one deny step, which the executor records with the case's other runs.
func (d *desk) Ban(ctx context.Context, by string, n cases.TicketNumber, why string, ban staff.Ban) error {
	return d.outcome(d.ban(ctx, by, n, why, ban))
}

// ban is Ban, with its errors as they come.
func (d *desk) ban(ctx context.Context, by string, n cases.TicketNumber, why string, ban staff.Ban) error {
	if err := d.record(order{By: by, Op: staff.OpBan, Ticket: n.String(), Why: why, Ban: ban.Type}); err != nil {
		return err
	}
	if _, err := d.find(n); err != nil {
		return err
	}
	if !slices.Contains(d.reasons, why) {
		return notCatalogued
	}
	return d.run(ctx, by, plans.Plan{Ticket: n.String(), Why: why,
		Steps: []plans.Step{{Kind: plans.KindDeny, Bans: []plans.Ban{{Type: ban.Type, Value: ban.Value}}}}})
}

// Vanish gives request, a request to vanish, to the worker's rights, which carry it out on the worker's own context,
// and gives the ticket number of its case.
func (d *desk) Vanish(ctx context.Context, by string, request nostr.Event) (cases.TicketNumber, error) {
	if err := d.record(order{By: by, Op: staff.OpVanish, Request: request.ID}); err != nil {
		return cases.TicketNumber{}, d.outcome(err)
	}
	ticket, err := carry(ctx, d, func(work context.Context) (cases.TicketNumber, error) {
		return d.rights.Vanish(work, request)
	})
	return ticket, d.outcome(err)
}

// Ticket moves the case numbered n to change.To, or refers it to change.Queue's staff queue when To is empty, in the
// case journal by the member by, as the case's states allow. A held case doesn't move by a ticket's order: approve or
// reject decides it, as each carries out the hold's end too.
func (d *desk) Ticket(ctx context.Context, by string, n cases.TicketNumber, change staff.Change) error {
	return d.outcome(d.ticket(ctx, by, n, change))
}

// ticket is Ticket, with its errors as they come.
func (d *desk) ticket(ctx context.Context, by string, n cases.TicketNumber, change staff.Change) error {
	o := order{By: by, Op: staff.OpTicket, Ticket: n.String(), To: change.To}
	op := casejournal.Move(change.To)
	if change.To == "" {
		o.Queue, op = &change.Queue, casejournal.Refer(change.Queue)
	}
	if err := d.record(o); err != nil {
		return err
	}
	if err := ctx.Err(); err != nil {
		return err
	}
	file, err := d.find(n)
	if err != nil {
		return err
	}
	if change.To != "" && file.Case.State() == cases.Held {
		return heldCase
	}
	_, err = d.cases.Apply(n, op, casejournal.Actor(by))
	return err
}

// Evidence gives the piece of the case numbered n's evidence that ref references, read by the member by for the case,
// which the sealed store records before it reads: an Online object's material, opened, or an Offline object as the
// store keeps it, sealed to the evidence key. A reference the case doesn't hold as evidence, its reporter's contact
// among them, it refuses.
func (d *desk) Evidence(ctx context.Context, by string, n cases.TicketNumber, ref cases.SealedRef) (staff.Evidence,
	error) {
	evidence, err := d.evidence(ctx, by, n, ref)
	return evidence, d.outcome(err)
}

// evidence is Evidence, with its errors as they come.
func (d *desk) evidence(ctx context.Context, by string, n cases.TicketNumber, ref cases.SealedRef) (staff.Evidence,
	error) {
	if err := d.record(order{By: by, Op: staff.OpEvidence, Ticket: n.String(), Ref: string(ref)}); err != nil {
		return staff.Evidence{}, err
	}
	if err := ctx.Err(); err != nil {
		return staff.Evidence{}, err
	}
	file, err := d.find(n)
	if err != nil {
		return staff.Evidence{}, err
	}
	if !slices.Contains(file.Case.Evidence, ref) {
		return staff.Evidence{}, notEvidence
	}
	material, err := d.material.Get(sealed.Ref(ref), sealed.Actor(by), readReason(n))
	if errors.Is(err, sealed.ErrClass) {
		record, err := d.material.Record(sealed.Ref(ref), sealed.Actor(by), readReason(n))
		if err != nil {
			return staff.Evidence{}, err
		}
		return staff.Evidence{Ref: ref, Kind: record.Kind, At: seconds(record.At), Sealed: record.Sealed}, nil
	}
	if err != nil {
		return staff.Evidence{}, err
	}
	return staff.Evidence{Ref: ref, Material: material}, nil
}

// record writes o, at the desk's time, in the record of orders: before the order is carried out, so the record holds
// every order given, by whom, even one a crash cuts short.
func (d *desk) record(o order) error {
	o.At = d.now().Unix()
	return d.orders.Append(o)
}

// find gives the case numbered n.
func (d *desk) find(n cases.TicketNumber) (casejournal.CaseFile, error) {
	file, found := d.cases.Get(n)
	if !found {
		return casejournal.CaseFile{}, casejournal.ErrNoCase
	}
	return file, nil
}

// hold is what the last hold the executor ran for a case holds: the events it holds, by ID, and the photos it
// quarantined, by hash.
type hold struct {
	events []string
	photos []string
}

// lastHold is the hold the executor last ran for the case numbered n, read from the record of its runs: the events
// its hold step copied into the hold store, and the photos its deny step banned by hash. It refuses a case with no
// hold on record (noHold).
func (d *desk) lastHold(n cases.TicketNumber) (hold, error) {
	runs, err := d.plans.Times(n)
	if err != nil {
		return hold{}, err
	}
	for index := len(runs) - 1; index >= 0; index-- {
		var found hold
		isHold := false
		for _, step := range runs[index].Plan.Steps {
			switch step.Kind {
			case plans.KindHold:
				found.events, isHold = slices.Clone(step.Events), true
			case plans.KindDeny:
				for _, ban := range step.Bans {
					if ban.Type == bans.Hash {
						found.photos = append(found.photos, ban.Value)
					}
				}
			}
		}
		if isHold {
			return found, nil
		}
	}
	return hold{}, noHold
}

// liftable are the photos of hashes, which the case numbered n's hold quarantined, whose ban the relay's ban list
// holds now for that case: one another case bans, or none does, stays as it is, since a lift ends a value's ban
// whichever case wrote it.
func (d *desk) liftable(hashes []string, n cases.TicketNumber) []plans.Photo {
	list, now := d.bans(), d.now()
	var photos []plans.Photo
	for _, hash := range hashes {
		if ban, isBanned := list.Match(bans.Hash, hash, now); isBanned && ban.Ticket == n.String() {
			photos = append(photos, plans.Photo{Hash: hash})
		}
	}
	return photos
}

// subjectOf is what the operator's records say of the case's subject beyond its value: whose it is, when that's
// known, and for an event of a replaceable or addressable kind the relay stores, its address. A key is its own, an
// address its key's, and an event its author's as the relay stores it; else the one owner the case traces, if one.
func (d *desk) subjectOf(ctx context.Context, file casejournal.CaseFile) (author, address string, err error) {
	subject := file.Case.Subject
	switch subject.Type {
	case cases.SubjectKey:
		return subject.Value, "", nil
	case cases.SubjectAddress:
		if parsed, err := nostr.ParseAddress(subject.Value); err == nil {
			return parsed.PubKey, "", nil
		}
	case cases.SubjectEvent:
		events, err := storedEvents(ctx, d.stored, nostr.Filter{IDs: []string{subject.Value}})
		if err != nil {
			return "", "", err
		}
		if len(events) == 1 {
			if at, isAddressed := events[0].Address(); isAddressed {
				address = at.String()
			}
			return events[0].PubKey, address, nil
		}
	}
	if owners := file.Traces.Owners; len(owners) == 1 {
		return owners[0], "", nil
	}
	return "", "", nil
}

// run runs plan, which by, a member of staff, ordered, on the executor, as theirs, on the worker's own context, and
// returns once it has run, or once ctx, the session's, ends first, while the plan goes on.
func (d *desk) run(ctx context.Context, by string, plan plans.Plan) error {
	_, err := carry(ctx, d, func(work context.Context) (struct{}, error) {
		return struct{}{}, d.plans.RunBy(work, plan, casejournal.Actor(by))
	})
	return err
}

// carry runs do on d's own context, counted among d's runs, and returns what it gives once it's done, or ctx's error
// once ctx ends first, leaving do to go on to its end.
func carry[T any](ctx context.Context, d *desk, do func(work context.Context) (T, error)) (T, error) {
	type result struct {
		value T
		err   error
	}
	done := make(chan result, 1)
	d.runs.Go(func() {
		value, err := do(d.work)
		done <- result{value, err}
	})
	select {
	case r := <-done:
		return r.value, r.err
	case <-ctx.Done():
		var none T
		return none, ctx.Err()
	}
}

// outcome counts an order, done when err is nil and failed otherwise, and gives err in the words a member reads.
func (d *desk) outcome(err error) error {
	if err != nil {
		d.tally.Add("staff.failed", 1)
		return wordsOf(err)
	}
	d.tally.Add("staff.orders", 1)
	return nil
}

// wordsOf is err in the words a member reads: the desk's own problem for what it names; the refusal of one of the
// relay's packages, each of which names a rule in fixed words, never a value; and err itself otherwise, which the
// staff channel gives as its own words when it's a strict.Problem or a strict.Errors, such as a case's refusal of a
// move, and as Failed when it's any other error, whose text may name a value.
func wordsOf(err error) error {
	switch {
	case err == nil:
		return nil
	case errors.Is(err, casejournal.ErrNoCase):
		return noCase
	case errors.Is(err, executor.ErrBusy):
		return busy
	case errors.Is(err, executor.ErrStale):
		return movedOn
	case errors.Is(err, executor.ErrNoTarget):
		return noTarget
	case errors.Is(err, executor.ErrFinal):
		return failedStep
	case errors.Is(err, errNotRead):
		return notReadable
	}
	if refusal, isRefusal := errors.AsType[plans.Error](err); isRefusal {
		return strict.Problem(refusal)
	}
	if refusal, isRefusal := errors.AsType[casejournal.Error](err); isRefusal {
		return strict.Problem(refusal)
	}
	if refusal, isRefusal := errors.AsType[sealed.Error](err); isRefusal {
		return strict.Problem(refusal)
	}
	if refusal, isRefusal := errors.AsType[rights.Error](err); isRefusal {
		return strict.Problem(refusal)
	}
	return err
}

// seconds is t in seconds since 1970, or zero for the zero time.
func seconds(t time.Time) int64 {
	if t.IsZero() {
		return 0
	}
	return t.Unix()
}
