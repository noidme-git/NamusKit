package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"slices"
	"time"

	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/executor"
	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/intake"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/notices"
	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/sealed"
)

// runnerActor is who the steps the worker runs for its executor change cases and read material as, in the case
// journal and in the sealed store: the executor, whose steps they are.
const runnerActor = executor.Actor

// eventsMaterial is the kind of material a seal step keeps the events it copies under, in the sealed store: JSON
// lines, each an event as the relay stored it. It's kept for the law (sealed.Offline), sealed to the evidence key for
// the instance's evidence retention, so staff read it off the server alone, where the evidence key's private half is.
const eventsMaterial = "events"

// The bounds of a seal step's evidence: each part, one object in the sealed store, holds at most mostPart bytes of
// events, and a step at most mostParts parts, as many as one evidence op of the case journal adds, so a step's
// evidence joins its case at once or not at all.
const (
	mostPart  = 4 << 20
	mostParts = 64
)

var (
	// errTooMuchEvidence is a seal step whose events need more parts than one step keeps.
	errTooMuchEvidence = errors.New("more events than one seal step keeps")
	// errNoBlobReader is a seal step that names blobs, which the worker has no way to read yet.
	errNoBlobReader = errors.New("blobs the worker has no way to read yet")
)

// storedReader reads every event filter matches that the relay stores, handing each to take, until take returns an
// error, which it returns.
type storedReader func(ctx context.Context, filter nostr.Filter, take func(nostr.Event) error) error

// steps carries out the steps of plans whose targets the worker makes itself (executor.Runner), on the worker's
// stores and the relay: seal, label, unlabel, notify-author and notify-reporter. The forget steps, which act on the
// write policy and the push relay, it has no way to carry out yet, so the executor refuses a plan that holds one.
type steps struct {
	cases     *casejournal.Store
	material  *sealed.Store
	notices   *notices.Notices
	operator  nostr.Signer // the operator's key, which signs labels and their deletions
	publisher publisher
	read      storedReader  // reads all the relay stores of a filter, by pages
	stored    follow.Source // reads the relay's stored events in one read, for the few a lookup finds
	tally     tally
}

// runnerFunc is a function as an executor.Runner.
type runnerFunc func(ctx context.Context, plan plans.Plan, step plans.Step, started time.Time) error

// Run calls f.
func (f runnerFunc) Run(ctx context.Context, plan plans.Plan, step plans.Step, started time.Time) error {
	return f(ctx, plan, step, started)
}

// runners are s's Runners, by the kind of step each runs.
func (s steps) runners() map[plans.Kind]executor.Runner {
	return map[plans.Kind]executor.Runner{
		plans.KindSeal:           runnerFunc(s.seal),
		plans.KindLabel:          runnerFunc(s.label),
		plans.KindUnlabel:        runnerFunc(s.unlabel),
		plans.KindNotifyAuthor:   runnerFunc(s.notifyAuthor),
		plans.KindNotifyReporter: runnerFunc(s.notifyReporter),
	}
}

// final is err as a step's failure that trying again can't mend (executor.ErrFinal).
func final(err error) error {
	return fmt.Errorf("%w: %w", executor.ErrFinal, err)
}

// noticeFailure is err, from package notices, as a step's failure: a refusal of the package's, which names a rule the
// step or the case breaks, fails it for good; the signer's or the mailbox's failure is tried again.
func noticeFailure(err error) error {
	if _, isRefusal := errors.AsType[notices.Error](err); isRefusal {
		return final(err)
	}
	return err
}

// publish publishes event, a step's, to the relay: a refusal fails the step for good, as publishing it again can't
// mend it; any other failure is tried again.
func (s steps) publish(ctx context.Context, event nostr.Event) error {
	err := s.publisher.Publish(ctx, event)
	if _, isRefused := errors.AsType[refused](err); isRefused {
		return final(err)
	}
	return err
}

// caseOf is the case whose ticket number is ticket, as the case journal holds it, and its number; a case it doesn't
// hold fails the step for good.
func (s steps) caseOf(ticket string) (cases.TicketNumber, cases.Case, error) {
	number, err := cases.ParseTicketNumber(ticket)
	if err != nil {
		return cases.TicketNumber{}, cases.Case{}, final(err)
	}
	file, found := s.cases.Get(number)
	if !found {
		return cases.TicketNumber{}, cases.Case{}, final(casejournal.ErrNoCase)
	}
	return number, file.Case, nil
}

// seal copies what a seal step names from the relay's store into the sealed store, for the step's case: every event
// the step's filters select (plans.Step.Filters), each once, as JSON lines, in parts of at most mostPart bytes, each
// an object of eventsMaterial. It traces the events' authors to the case, so the cases about one key find each other,
// but a gift wrap's, whose key is made for that wrap alone; then it adds the parts to the case's evidence, by one op,
// at once, as its last change. A step that finds nothing on the relay, as when an author deleted what it names,
// keeps nothing.
//
// A step run again once its parts are the case's newest evidence, put since the step started, has been done, and
// does nothing more; one a stop cut short before its evidence op seals again, and the parts it put before, which no
// case names, the sealed store shreds at their retention. A seal of the same case in the same second by a plan before
// would pass for this step's, which a case's plans, run one after another and each ending in a move, don't make.
//
// It reads the relay's store alone. A plan that seals held events, whose only copy is in the hold store, releases them
// too, and one that seals blobs deletes them through the blob server: the worker reaches neither yet, so the executor
// refuses such a plan before it runs (executor.ErrNoTarget), and a step that names blobs anyway fails for good.
func (s steps) seal(ctx context.Context, _ plans.Plan, step plans.Step, started time.Time) error {
	if len(step.Blobs) > 0 {
		return final(errNoBlobReader)
	}
	number, c, err := s.caseOf(step.Ticket)
	if err != nil {
		return err
	}
	if done, err := s.sealedSince(c, started); err != nil || done {
		return err
	}
	filters, err := step.Filters()
	if err != nil {
		return final(err)
	}
	var (
		part   bytes.Buffer
		parts  []cases.SealedRef
		owners []string
		seen   = map[string]bool{}
	)
	keep := func() error {
		if part.Len() == 0 {
			return nil
		}
		if len(parts) == mostParts {
			return final(errTooMuchEvidence)
		}
		ref, err := s.material.Put(eventsMaterial, part.Bytes())
		if err != nil {
			return err
		}
		parts = append(parts, cases.SealedRef(ref))
		part.Reset()
		return nil
	}
	for _, filter := range filters {
		err := s.read(ctx, filter, func(event nostr.Event) error {
			if seen[event.ID] {
				return nil
			}
			seen[event.ID] = true
			line, err := json.Marshal(event)
			if err != nil {
				return err
			}
			if part.Len() > 0 && part.Len()+len(line)+1 > mostPart {
				if err := keep(); err != nil {
					return err
				}
			}
			part.Write(line)
			part.WriteByte('\n')
			if event.Kind != giftWrap && !slices.Contains(owners, event.PubKey) {
				owners = append(owners, event.PubKey)
			}
			return nil
		})
		if err != nil {
			return err
		}
	}
	if err := keep(); err != nil {
		return err
	}
	for chunk := range slices.Chunk(owners, mostTraced) {
		if err := s.change(number, casejournal.Trace(casejournal.Traces{Owners: chunk})); err != nil {
			return err
		}
	}
	if len(parts) == 0 {
		return nil
	}
	if err := s.change(number, casejournal.Evidence(parts...)); err != nil {
		return err
	}
	s.tally.Add("evidence.sealed", len(seen))
	return nil
}

// mostTraced is the most values of one kind a trace op of the case journal adds.
const mostTraced = 64

// change makes op to the case numbered n, by runnerActor; a case the journal doesn't have fails the step for good.
func (s steps) change(n cases.TicketNumber, op casejournal.Op) error {
	_, err := s.cases.Apply(n, op, runnerActor)
	if errors.Is(err, casejournal.ErrNoCase) {
		return final(err)
	}
	return err
}

// sealedSince reports whether c's newest evidence is a part of eventsMaterial put at or after started: what a seal
// step that started then adds to its case, last.
func (s steps) sealedSince(c cases.Case, started time.Time) (bool, error) {
	if len(c.Evidence) == 0 {
		return false, nil
	}
	trail, err := s.material.Trail(sealed.Ref(c.Evidence[len(c.Evidence)-1]))
	switch {
	case errors.Is(err, sealed.ErrNotFound):
		return false, nil
	case err != nil:
		return false, err
	case len(trail) == 0:
		return false, nil
	}
	put := trail[0]
	return put.Op == sealed.OpPut && put.Kind == eventsMaterial && !put.At.Before(started), nil
}

// label publishes the operator's label a label step names (notices.Label), dated when the step started, so a step
// run again publishes the same event.
func (s steps) label(ctx context.Context, _ plans.Plan, step plans.Step, started time.Time) error {
	label, err := notices.Label(ctx, s.operator, step, started)
	if err != nil {
		return noticeFailure(err)
	}
	if err := s.publish(ctx, label); err != nil {
		return err
	}
	s.tally.Add("labels.published", 1)
	return nil
}

// unlabel publishes the deletion of the operator's labels an unlabel step withdraws (notices.Unlabel), of those the
// relay stores that name one of what it names; with none, as when a run before deleted them, it's done.
func (s steps) unlabel(ctx context.Context, _ plans.Plan, step plans.Step, started time.Time) error {
	labels, err := s.labelsOn(ctx, step)
	if err != nil {
		return err
	}
	deletion, found, err := notices.Unlabel(ctx, s.operator, step, labels, started)
	if err != nil || !found {
		return noticeFailure(err)
	}
	if err := s.publish(ctx, deletion); err != nil {
		return err
	}
	s.tally.Add("labels.withdrawn", 1)
	return nil
}

// labelsOn are the operator's labels the relay stores in step's namespace that name one of what step names: an event
// by its ID, an address or a key, each once, in that order.
func (s steps) labelsOn(ctx context.Context, step plans.Step) ([]nostr.Event, error) {
	var labels []nostr.Event
	for _, named := range []struct {
		tag    string
		values []string
	}{{"e", step.Events}, {"a", step.Addresses}, {"p", step.Keys}} {
		if len(named.values) == 0 {
			continue
		}
		found, err := storedEvents(ctx, s.stored, nostr.Filter{Kinds: []nostr.Kind{labelKind},
			Authors: []string{s.operator.PublicKey()},
			Tags:    map[string][]string{"L": {step.Namespace}, named.tag: named.values}})
		if err != nil {
			return nil, err
		}
		for _, label := range found {
			if !slices.ContainsFunc(labels, func(e nostr.Event) bool { return e.ID == label.ID }) {
				labels = append(labels, label)
			}
		}
	}
	return labels, nil
}

// notifyAuthor tells each key a notify-author step names the outcome of the plan's case, privately, from the
// operator's key (notices.AuthorNotice), with the plan's reason for a removal, dated when the step started, so a step
// run again sends the notice its reader has already. It writes in the profile's fallback languages: the worker
// reads no language from a case's subject yet.
func (s steps) notifyAuthor(ctx context.Context, plan plans.Plan, step plans.Step, started time.Time) error {
	_, c, err := s.caseOf(plan.Ticket)
	if err != nil {
		return err
	}
	for _, key := range step.Keys {
		wrap, err := s.notices.AuthorNotice(ctx, notices.Notice{Case: c, Outcome: step.Outcome,
			Why: reasonFor(plan, step), To: key, At: started})
		if err != nil {
			return noticeFailure(err)
		}
		if err := s.publish(ctx, wrap); err != nil {
			return err
		}
		s.tally.Add("notices.sent", 1)
	}
	return nil
}

// notifyReporter tells the reporter of the plan's case its outcome, privately, from the operator's key
// (notices.ReporterUpdate), to the key their report came from, as the case's sealed reporter material keeps it,
// dated when the step started. A case with no reporter, one whose reporter left a contact alone, which the operator's
// own channels reach, and one whose material is shredded or gone, has no one the step tells.
func (s steps) notifyReporter(ctx context.Context, plan plans.Plan, step plans.Step, started time.Time) error {
	number, c, err := s.caseOf(plan.Ticket)
	if err != nil || c.Reporter == "" {
		return err
	}
	raw, err := s.material.Get(sealed.Ref(c.Reporter), sealed.Actor(runnerActor), readReason(number))
	switch {
	case errors.Is(err, sealed.ErrShredded), errors.Is(err, sealed.ErrNotFound):
		return nil
	case err != nil:
		return err
	}
	reporter, err := intake.ParseReporter(raw)
	if err != nil {
		return final(err)
	}
	if reporter.Key == "" {
		return nil
	}
	wrap, err := s.notices.ReporterUpdate(ctx, notices.Notice{Case: c, Outcome: step.Outcome,
		Why: reasonFor(plan, step), To: reporter.Key, At: started})
	if err != nil {
		return noticeFailure(err)
	}
	if err := s.publish(ctx, wrap); err != nil {
		return err
	}
	s.tally.Add("updates.sent", 1)
	return nil
}

// reasonFor is the reason a notice of step's outcome gives: the plan's, for a removal, and none for a hold or an
// approval, which give none.
func reasonFor(plan plans.Plan, step plans.Step) string {
	if step.Outcome == plans.OutcomeRemoved {
		return plan.Why
	}
	return ""
}
