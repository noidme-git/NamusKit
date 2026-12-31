package main

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"sort"
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/executor"
	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/holds"
	"github.com/noidme-git/NamusKit/relay/intake"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/notices"
	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/spool"
)

// planRunner runs a plan to its end: the operator's executor, which journals the plan and each step it runs, so a
// plan a stop cut short goes on from where it was.
type planRunner interface {
	// Run runs plan, every step in order, and returns once its last step has run, or with the error that stopped it.
	Run(ctx context.Context, plan plans.Plan) error
}

// worker takes what comes to the operator into cases, the reports people wrap to the report key and the drafts the
// relay's own services write, and carries out what intake's Result says each case asks next, in its order: it
// answers the reporter, acknowledges the case, runs its automatic hold, and last deletes the report's wrap from the
// relay, so the relay keeps no copy of it. Several goroutines may use it at once.
type worker struct {
	intake    *intake.Intake
	notices   *notices.Notices   // writes the reporter's update, wrapped from the operator's key
	publisher publisher          // publishes the update to the relay
	cases     *casejournal.Store // where the cases stand
	drafts    *spool.Spool       // the drafts the relay's services write
	instance  plans.Instance     // what a hold's plan needs of the instance
	stored    follow.Source      // reads the relay's stored events: its scan, or its socket where it has none
	executor  planRunner         // runs a hold's plan
	relay     executor.Relay     // deletes the wraps intake is done with
	clock     follow.Clock
	tally     tally
	later     later // the wraps refused as rate-limited, until they're taken again
}

// stuck is a failure of a report's or a draft's next steps that trying again can't mend, as a notice the operator's
// templates can't write, or an update or a hold that's refused: the worker counts it and goes on to the next,
// leaving the case where it stands, which its staff see in the queue, and the report's wrap on the relay.
type stuck struct {
	err error
}

// Error renders the failure.
func (s stuck) Error() string {
	return "a step that can't be done: " + s.err.Error()
}

// Unwrap gives the failure's cause.
func (s stuck) Unwrap() error {
	return s.err
}

// takeWrap takes wrap, a gift wrap made for the report key, as the worker's follower hands it on, and carries out
// what its case asks next. It returns an error only for a failure trying again may mend, such as a store or the
// relay that failed, which stops the follower, so it reads the wrap again after a wait; a wrap refused as
// rate-limited it holds (later), to take again once its RetryAfter has passed.
func (w *worker) takeWrap(ctx context.Context, wrap nostr.Event) error {
	result, err := w.intake.Wrap(ctx, wrap, intake.Origin{})
	if err != nil {
		return err
	}
	switch result.Outcome {
	case intake.Opened:
		w.tally.Add("reports.opened", 1)
	case intake.Joined:
		w.tally.Add("reports.joined", 1)
	case intake.Repeated:
		w.tally.Add("reports.repeated", 1)
	case intake.Refused:
		if result.Problem == intake.RateLimited {
			w.tally.Add("reports.later", 1)
			w.later.put(wrap, w.clock.Now().Add(result.RetryAfter))
			return nil
		}
		w.tally.Add("reports.refused", 1)
	}
	return w.settle(w.act(ctx, result, false))
}

// takeDrafts takes each draft the spool holds into its case, carries out what the case asks next, and acknowledges
// the draft, which removes it. A draft intake refuses it acknowledges too, as no later pass takes it; a file that
// isn't a whole draft it leaves for the operator. It returns an error for a failure trying again may mend, leaving
// that draft and those after it for the next pass.
func (w *worker) takeDrafts(ctx context.Context) error {
	entries, err := w.drafts.List()
	if err != nil {
		return err
	}
	for _, entry := range entries {
		if entry.Err != nil {
			w.tally.Add("drafts.damaged", 1)
			continue
		}
		result, err := w.intake.Draft(ctx, entry.Draft)
		if err != nil {
			return err
		}
		switch result.Outcome {
		case intake.Opened:
			w.tally.Add("drafts.opened", 1)
		case intake.Joined:
			w.tally.Add("drafts.joined", 1)
		default:
			w.tally.Add("drafts.refused", 1)
		}
		if err := w.settle(w.act(ctx, result, true)); err != nil {
			return err
		}
		if err := w.drafts.Ack(entry.Name); err != nil {
			return err
		}
	}
	return nil
}

// settle is what err, from a report's or a draft's next steps, leaves for the caller: nil for none, and for a step
// that's stuck, which it counts; err itself for a failure trying again may mend, which it counts too.
func (w *worker) settle(err error) error {
	if err == nil {
		return nil
	}
	if _, isStuck := errors.AsType[stuck](err); isStuck {
		w.tally.Add("steps.stuck", 1)
		return nil
	}
	if !errors.Is(err, context.Canceled) && !errors.Is(err, context.DeadlineExceeded) {
		w.tally.Add("steps.failed", 1)
	}
	return err
}

// act carries out what result asks next, as package intake orders it: the reporter's update, which it sends when
// Update names a key to; the move to acknowledged, after an acknowledgement, and for a draft, while the case stands
// received; the automatic hold, once the case is acknowledged; and last the step that deletes the report's wrap. A
// hold that's stuck it counts, and goes on to the delete, as taking the wrap again can't mend it; any other failure
// stops it before the delete, so the wrap is taken again with what's still owed it.
func (w *worker) act(ctx context.Context, result intake.Result, isDraft bool) error {
	acknowledged, err := w.answer(ctx, result)
	if err != nil {
		return err
	}
	c := result.Case
	if acknowledged || isDraft && (result.Outcome == intake.Opened || result.Outcome == intake.Joined) {
		if c, err = w.acknowledge(result.Number); err != nil {
			return err
		}
	}
	if result.Hold.Name != "" && c.State() == cases.Acknowledged {
		if err := w.hold(ctx, c, result.Hold); err != nil {
			if _, isStuck := errors.AsType[stuck](err); !isStuck {
				return err
			}
			// Taking the wrap again can't mend a hold that's stuck, so the wrap still goes; staff see the case.
			w.tally.Add("steps.stuck", 1)
		}
	}
	if result.Delete.Kind != "" {
		return w.deleteWrap(ctx, result.Delete)
	}
	return nil
}

// answer sends the reporter the update result owes them, when Update names a key to, and reports whether it sent an
// acknowledgement. The update is dated when the case opened, so one sent again, as after a stop, is the same message
// the reporter's app has already. A failed ticket it counts and doesn't send, as package notices has no notice, with
// its words, for a failed ticket yet.
func (w *worker) answer(ctx context.Context, result intake.Result) (bool, error) {
	update := result.Update
	switch {
	case update.To == "":
		return false, nil
	case update.State != cases.TicketAcknowledged:
		w.tally.Add("updates.failed.unsent", 1)
		return false, nil
	}
	wrap, err := w.notices.ReporterUpdate(ctx, notices.Notice{Case: result.Case, To: update.To,
		Digest: update.Digest, At: result.Case.Trail[0].At})
	if err != nil {
		return false, stuck{fmt.Errorf("the reporter's update: %w", err)}
	}
	if err := w.publisher.Publish(ctx, wrap); err != nil {
		if _, isRefused := errors.AsType[refused](err); isRefused {
			return false, stuck{err}
		}
		return false, err
	}
	w.tally.Add("updates.sent", 1)
	return true, nil
}

// acknowledge moves the case numbered n to acknowledged while it stands received, as intake's actor, and returns
// the case as it then stands.
func (w *worker) acknowledge(n cases.TicketNumber) (cases.Case, error) {
	file, found := w.cases.Get(n)
	if !found {
		return cases.Case{}, stuck{casejournal.ErrNoCase}
	}
	if file.Case.State() != cases.Received {
		return file.Case, nil
	}
	file, err := w.cases.Apply(n, casejournal.Move(cases.Acknowledged), intakeActor)
	if errors.Is(err, cases.NotAMove) {
		return cases.Case{}, stuck{err}
	}
	return file.Case, err
}

// hold plans rule's hold of c's subject, given the subject's live events, refers c to the rule's staff queue, and
// runs the plan, whose last step moves c to held. A hold the instance can't plan, or whose steps' targets the worker
// wasn't given, is stuck. One whose plan runs already, as one a stop cut short, which the executor resumes, is done,
// and so is one of a case staff decided meanwhile, of which the executor runs nothing: their decision stands.
func (w *worker) hold(ctx context.Context, c cases.Case, rule holds.Rule) error {
	events, err := w.liveEvents(ctx, c.Subject)
	if err != nil {
		return err
	}
	held, err := rule.Hold(c, events, nil, w.instance)
	if err != nil {
		return stuck{fmt.Errorf("the hold's plan: %w", err)}
	}
	if held.Queue != "" {
		number := cases.TicketNumberOf(c.ID)
		if _, err := w.cases.Apply(number, casejournal.Refer(held.Queue), intakeActor); err != nil &&
			!errors.Is(err, casejournal.ErrInQueue) {
			return err
		}
	}
	switch err := w.executor.Run(ctx, held.Plan); {
	case errors.Is(err, executor.ErrBusy), errors.Is(err, executor.ErrStale):
		return nil
	case errors.Is(err, executor.ErrNoTarget), errors.Is(err, executor.ErrFinal), errors.Is(err, executor.ErrOptions):
		return stuck{fmt.Errorf("the hold: %w", err)}
	case err != nil:
		return err
	}
	w.tally.Add("holds.run", 1)
	return nil
}

// liveEvents are the IDs of subject's events a hold hides: the event an event's subject names, which the hold's
// step copies from the relay's store if it still holds it, and each version of an address the relay stores. A blob
// or a key names no event a hold takes.
func (w *worker) liveEvents(ctx context.Context, subject cases.Subject) ([]string, error) {
	if subject.Type == cases.SubjectEvent {
		return []string{subject.Value}, nil
	}
	filter, found := subjectFilter(subject)
	if !found {
		return nil, nil
	}
	events, err := storedEvents(ctx, w.stored, filter)
	if err != nil {
		return nil, err
	}
	ids := make([]string, 0, len(events))
	for _, event := range events {
		ids = append(ids, event.ID)
	}
	return ids, nil
}

// deleteWrap runs step, intake's delete of the wrap it's done with: a delete-events step naming the wrap's ID, which
// the relay's store deletes. It refuses, as stuck, a step that names anything but events by ID.
func (w *worker) deleteWrap(ctx context.Context, step plans.Step) error {
	if step.Kind != plans.KindDeleteEvents || len(step.Events) == 0 || len(step.Addresses) > 0 ||
		len(step.Keys) > 0 || len(step.WrapsTo) > 0 {
		return stuck{errors.New("a delete of more than the wrap intake is done with")}
	}
	if err := w.relay.Delete(ctx, nostr.Filter{IDs: step.Events}); err != nil {
		if errors.Is(err, executor.ErrFinal) {
			return stuck{err}
		}
		return err
	}
	w.tally.Add("wraps.deleted", len(step.Events))
	return nil
}

// later holds the wraps intake refused as rate-limited, each until it may be taken again, at most mostLater of them:
// past that, it lets each new one go. It's the worker's memory alone. A wrap it lets go, and those it holds when the
// worker stops, stay on the relay, as nothing deleted them; but the reports' follower moved past each once the worker
// took it, so it reads one again only when its next read, from its resume point less its margin (package follow),
// still reaches the wrap's date, which isn't certain: until then, the report gets no answer and opens no case.
type later struct {
	lock  sync.Mutex
	held  []delayed     // the earliest first, and of those held until the same time, the first held first
	wake  chan struct{} // holds a signal when held has changed
	count int           // the most it holds; zero means mostLater
}

// delayed is a wrap held until a time.
type delayed struct {
	wrap  nostr.Event
	until time.Time
}

// mostLater is how many rate-limited wraps the worker holds at most.
const mostLater = 10_000

// put holds wrap until until, after those held until then or before, unless it holds as many as it may.
func (l *later) put(wrap nostr.Event, until time.Time) {
	l.lock.Lock()
	defer l.lock.Unlock()
	most := l.count
	if most == 0 {
		most = mostLater
	}
	if len(l.held) >= most {
		return
	}
	at := sort.Search(len(l.held), func(i int) bool { return l.held[i].until.After(until) })
	l.held = slices.Insert(l.held, at, delayed{wrap: wrap, until: until})
	l.changed()
}

// restore holds wraps again, in order, until until, a time due gave them for, before those held until then or later:
// it takes back the wraps due gave that weren't taken. It holds them whatever its count, as it held them before.
func (l *later) restore(wraps []nostr.Event, until time.Time) {
	if len(wraps) == 0 {
		return
	}
	l.lock.Lock()
	defer l.lock.Unlock()
	back := make([]delayed, 0, len(wraps)+len(l.held))
	for _, wrap := range wraps {
		back = append(back, delayed{wrap: wrap, until: until})
	}
	l.held = append(back, l.held...)
	slices.SortStableFunc(l.held, func(a, b delayed) int { return a.until.Compare(b.until) })
	l.changed()
}

// changed signals wake that what's held has changed. The caller holds lock.
func (l *later) changed() {
	if l.wake == nil {
		l.wake = make(chan struct{}, 1)
	}
	select {
	case l.wake <- struct{}{}:
	default:
	}
}

// due takes the wraps held until now or before, the earliest first, and gives when the next one is due, or the zero
// time when it holds none, and the channel that's signalled when that changes.
func (l *later) due(now time.Time) ([]nostr.Event, time.Time, <-chan struct{}) {
	l.lock.Lock()
	defer l.lock.Unlock()
	if l.wake == nil {
		l.wake = make(chan struct{}, 1)
	}
	var taken []nostr.Event
	for len(l.held) > 0 && !l.held[0].until.After(now) {
		taken = append(taken, l.held[0].wrap)
		l.held = l.held[1:]
	}
	var next time.Time
	if len(l.held) > 0 {
		next = l.held[0].until
	}
	return taken, next, l.wake
}

// retake gives each wrap held to take as it's due, on clock, the earliest first, until ctx ends or a take fails
// with an error trying again may mend. It then holds that wrap again, with the due wraps after it, ahead of those
// due later, and returns the error, so its caller's next retake takes them.
func (l *later) retake(ctx context.Context, clock follow.Clock, take func(context.Context, nostr.Event) error) error {
	for {
		now := clock.Now()
		taken, next, wake := l.due(now)
		for i, wrap := range taken {
			if err := take(ctx, wrap); err != nil {
				l.restore(taken[i:], now)
				return err
			}
		}
		if len(taken) > 0 {
			continue
		}
		var timer <-chan time.Time
		if !next.IsZero() {
			timer = clock.After(next.Sub(clock.Now()))
		}
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-wake:
		case <-timer:
		}
	}
}
