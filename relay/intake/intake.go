package intake

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/netip"
	"strings"
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/holds"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/ratelimit"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// ReportMaterial is the kind of material intake keeps each report under in the sealed store: the report as it came,
// with its details, its contact and its proofs. The instance's schedule names it, with its class and how long it's
// kept, as it names every kind of material the store keeps.
const ReportMaterial = "report"

// draftPrefix begins the ID of each case a draft opens, and no report's: a reporter picks a report's ID, so one who
// could work out a draft's JSON before the relay's service writes it could otherwise take its ticket number first.
const draftPrefix = "draft:"

// Cases is the operator's case store, as intake opens cases in it and finds them: package casejournal's, through an
// adapter the program writes, which opens each case as the actor "system:intake".
type Cases interface {
	// Open opens c, a case not yet opened (cases.Open), at the store's time, by the store's table, and keeps it under
	// its ticket number, worked out from its ID. It returns the case as opened, or an error, such as for a number
	// another case holds.
	Open(ctx context.Context, c cases.Case) (cases.Case, error)
	// Find returns the case under the ticket number n, and whether there's one.
	Find(ctx context.Context, n cases.TicketNumber) (cases.Case, bool, error)
}

// Material is the operator's sealed store (package sealed), as intake keeps a case's material in it and reads it
// back, through an adapter the program writes, which reads as the actor "system:intake".
type Material interface {
	// Keep keeps data as material of kind, sealed, and returns its reference.
	Keep(ctx context.Context, kind string, data []byte) (cases.SealedRef, error)
	// Read returns the material ref references, read for the case numbered n, which the store's index records.
	Read(ctx context.Context, ref cases.SealedRef, n cases.TicketNumber) ([]byte, error)
}

// Options are what an Intake works with. Each is required but Repeats and Evidence, whose zero values are their
// defaults, and HoldRules and Records, which go together.
type Options struct {
	// Mailbox opens the gift wraps made for the report key: the key the operator's catalogue announces for reports,
	// which is never the operator's own (contract.Mailbox).
	Mailbox contract.Mailbox
	// Catalogue gives the operator's report catalogue as it stands, as ParseCatalogue reads it from the document the
	// operator signs, so a new copy counts from the next report on. Until it gives a reason, as the zero Catalogue a
	// program holds before it has read the operator's copy, Wrap and Public take no report: they return
	// ErrNoCatalogue, and the caller takes the report again later. Drafts don't wait for it.
	Catalogue func() Catalogue
	// Cases opens the cases and finds them.
	Cases Cases
	// Material keeps the reports, sealed.
	Material Material
	// Now is the time.
	Now func() time.Time
	// Limits are how many reports it takes from one source: DefaultLimits for the kits' own pace, or the
	// operator's.
	Limits Limits
	// Repeats are how it combines a reporter's repeated reports; the zero Repeats for a day's window.
	Repeats Repeats
	// Evidence is how much evidence it takes with one report; the zero EvidenceLimits for the defaults.
	Evidence EvidenceLimits
	// HoldRules gives the operator's automatic hold rules as they stand (package holds), as holds.Rules reads them
	// from the operator's page, so a new copy counts from the next report on; nil for none, which holds nothing.
	HoldRules func() holds.Rules
	// Records are what the hold rules weigh a report by beyond the report itself; required with HoldRules.
	Records Records
	// Random is where the salt of the keyed hashes the limits, the repeats and the holds keep reporters under is read
	// from, such as crypto/rand's Reader.
	Random io.Reader
}

// Error is a refusal of this package's own.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

// ErrOptions is Options New refuses. The error it wraps says what's missing or wrong.
const ErrOptions Error = "intake: options refused"

// ErrNoCatalogue is the error Wrap and Public return while the catalogue gives no reason (Options.Catalogue).
const ErrNoCatalogue Error = "intake: no catalogue with a reason yet"

// Intake takes reports and drafts and opens a case for each. It takes one at a time; several goroutines may call it.
type Intake struct {
	mailbox   contract.Mailbox
	catalogue func() Catalogue
	cases     Cases
	material  Material
	now       func() time.Time
	evidence  EvidenceLimits // with its defaults
	limits    *limiter
	lock      sync.Mutex // held while a report or a draft is checked against the cases and opens one
	repeats   *repeats   // under lock
	holding   *holding   // under lock
}

// New makes an Intake. It returns ErrOptions for options that leave one out, for hold rules without records, for
// evidence limits below zero, for limits that set no pace per key or a pace without a burst of 1 or more and a time
// above zero, for repeats with a window or a count below zero, and for randomness that runs out before a salt.
func New(o Options) (*Intake, error) {
	missing := ""
	switch {
	case o.Mailbox == nil:
		missing = "no mailbox"
	case o.Catalogue == nil:
		missing = "no catalogue"
	case o.Cases == nil:
		missing = "no case store"
	case o.Material == nil:
		missing = "no material store"
	case o.Now == nil:
		missing = "no clock"
	case o.HoldRules != nil && o.Records == nil:
		missing = "hold rules without records"
	case o.Evidence.Pieces < 0 || o.Evidence.Bytes < 0:
		missing = "evidence limits below zero"
	case o.Random == nil:
		missing = "no randomness"
	}
	if missing != "" {
		return nil, fmt.Errorf("%w: %s", ErrOptions, missing)
	}
	keyer, err := ratelimit.NewKeyer(o.Random)
	if err != nil {
		return nil, fmt.Errorf("%w: %w", ErrOptions, err)
	}
	limits, err := newLimiter(o.Limits, keyer, o.Now)
	if err != nil {
		return nil, fmt.Errorf("%w: %w", ErrOptions, err)
	}
	repeats, err := newRepeats(o.Repeats, keyer)
	if err != nil {
		return nil, fmt.Errorf("%w: %w", ErrOptions, err)
	}
	return &Intake{mailbox: o.Mailbox, catalogue: o.Catalogue, cases: o.Cases, material: o.Material, now: o.Now,
		evidence: o.Evidence.withDefaults(), limits: limits, repeats: repeats,
		holding: &holding{rules: o.HoldRules, records: o.Records, keyer: keyer}}, nil
}

// Origin is where a report came from, as the caller knows it, for the limits by device and by network (Limits), and
// for the holds, which count only attested reporters; its zero value when it doesn't know, as for a report read back
// from the relay's store.
type Origin struct {
	// Device names the device the report came from, as the relay names devices: a keyed value, never the device's
	// own ID; empty when unknown.
	Device string
	// Network is the address the report came from; the zero Addr when unknown.
	Network netip.Addr
	// AttestedKey is the key the connection the report came over logged in as (NIP-42), as 64 lowercase hex digits,
	// when the device was attested too, as the operator's instance asks; empty otherwise. The holds take a reporter
	// as attested only when it's the key their report came from.
	AttestedKey string
}

// Outcome says what became of a report.
type Outcome string

// The four outcomes.
const (
	// Opened is a report that opened a case of its own.
	Opened Outcome = "opened"
	// Joined is a report that joined a case already open, and opened none: the same report sent again, as when its
	// answer was lost, or the same draft taken again.
	Joined Outcome = "joined"
	// Repeated is a report that repeats its reporter's earlier report, about the same subject, for the same reason,
	// soon after it (Repeats): it joined that first report's case, which Case and Number give, and opened none. Its
	// own ticket fails, as a copy of a report already made (Result.Update): the first report's ticket follows the
	// case, and the case keeps no trace of the repeat's.
	Repeated Outcome = "repeated"
	// Refused is a report that opened no case and joined none; Problem says why.
	Refused Outcome = "refused"
)

// Result is what became of one report or draft.
type Result struct {
	// Outcome says what became of it.
	Outcome Outcome
	// Case is the case it opened or joined, as the case store holds it; the zero Case when it was refused.
	Case cases.Case
	// Number is the case's ticket number, which the reporter quotes.
	Number cases.TicketNumber
	// Report is the report as ParseReport read it, when intake read one; the zero Report for a draft, and for a
	// report refused before it was read.
	Report Report
	// Problem says why it was refused; empty when it wasn't.
	Problem strict.Problem
	// RetryAfter is how long until the limits take another report from where this one came: set when it was refused
	// with RateLimited, and zero otherwise.
	RetryAfter time.Duration
	// Update is what the program tells the reporter at once (TicketUpdate), under the report's own ticket number, to
	// the key that made it. It's acknowledged for a report that opened its case, and for one that joined its case
	// while the case still stands received, as when the acknowledgement didn't go. It's failed for a report that
	// repeats an earlier one (Repeated), and for one refused for good once intake read its ID from the key that made
	// it, as a wrap's seal or a public report's signature proves: Duplicate, the catalogue's refusals and the rest.
	// It's the zero TicketUpdate, whose To is empty, for a report that joined its case once the case moved on, as its
	// acknowledgement went; for one refused with RateLimited, which the program takes again after RetryAfter; for one
	// refused before intake read its ID, or whose signature fails, as no key is known to have made it; for a wrap
	// made for another key; and for a draft, which no reporter waits on.
	Update TicketUpdate
	// Hold is the automatic hold rule (package holds) that holds the case's subject at once, which the program plans
	// with the rule's Hold and runs once the case is acknowledged: set when a rule holds a case a report or draft
	// opened, or one it joined while the case still stands received or acknowledged, as when the hold didn't run;
	// the zero Rule, whose Name is empty, otherwise.
	Hold holds.Rule
	// Delete deletes the gift wrap the report came in from the relay, so the relay keeps no copy of it: a
	// delete-events step (package plans) naming the wrap's ID, for the program to run once it has done the rest. It's
	// set for a wrap made for the report key that intake is done with: one that opened a case, joined one, repeated
	// one or was refused for good. It's the zero Step for a wrap refused with RateLimited, which the program takes
	// again after RetryAfter; for an event that isn't the report key's to delete, whatever the mailbox refused it
	// with: one of another kind than a gift wrap's, 1059, such as a note or a request to vanish given to Wrap by
	// mistake, one made for another key or for several (contract.NotForThisKey), and one whose ID isn't the one its
	// fields give (nostr.Event's ComputeID), as one someone changed, whose ID may name another event; and for a public
	// report and a draft, which came in no wrap.
	Delete plans.Step
}

// Wrap takes a gift wrap made for the report key: it opens it with the report key's mailbox and takes the report
// inside, a rumor its sender's seal vouches for, as its reporter's. from is where the wrap came from, when the caller
// knows.
//
// It returns the Result, Refused for a wrap the mailbox refuses with a strict.Problem, such as contract.NotForThisKey
// for one made for another key, and with the step that deletes the wrap once intake is done with it (Result.Delete);
// and an error when it can't finish, so the caller takes the wrap again later: ErrNoCatalogue while the catalogue
// gives no reason, the context's when it ends, the mailbox's when it fails otherwise, the stores', and the records'.
func (in *Intake) Wrap(ctx context.Context, wrap nostr.Event, from Origin) (Result, error) {
	if err := ctx.Err(); err != nil {
		return Result{}, err
	}
	var result Result
	unwrapped, err := in.mailbox.Unwrap(ctx, wrap)
	switch problem, isRefusal := problemOf(err); {
	case err == nil:
		result, err = in.takeEvent(ctx, unwrapped.Rumor, from, false)
		if err != nil {
			return Result{}, err
		}
	case isRefusal:
		result = refused(Result{}, problem)
	default:
		return Result{}, err
	}
	if result.Problem != RateLimited && in.isTheReportKeys(wrap) {
		result.Delete = plans.Step{Kind: plans.KindDeleteEvents, Events: []string{wrap.ID}}
	}
	return result, nil
}

// giftWrapKind is the kind of a gift wrap (NIP-59).
const giftWrapKind nostr.Kind = 1059

// isTheReportKeys reports whether wrap is the report key's to delete: a gift wrap, of kind 1059, made for the report
// key, as its one p tag says, as a mailbox reads it (contract.Mailbox), whose ID is the one its fields give
// (nostr.Event's ComputeID). It reads the wrap itself, never the mailbox's refusal, which may name a problem it found
// before it read whom the wrap is for.
func (in *Intake) isTheReportKeys(wrap nostr.Event) bool {
	to := wrap.TagValues("p")
	return wrap.Kind == giftWrapKind && len(to) == 1 && to[0] == in.mailbox.PublicKey() && wrap.ID == wrap.ComputeID()
}

// Public takes a public report: an event of kind 1984, signed by its reporter. from is where it came from, when the
// caller knows.
//
// It returns the Result, Refused with nostr's WrongID or BadSignature for an event whose ID or signature fails; and
// an error when it can't finish, as Wrap does.
func (in *Intake) Public(ctx context.Context, event nostr.Event, from Origin) (Result, error) {
	if err := ctx.Err(); err != nil {
		return Result{}, err
	}
	return in.takeEvent(ctx, event, from, true)
}

// Draft takes a draft one of the relay's own services wrote, such as a blob server's report, as the program reads
// it from its spool. It opens a report case about the draft's subject, for its reason, on its class, under an ID
// that names nothing: "draft:", then the SHA-256 of the draft's JSON, as the spool names it, so a draft taken again
// joins its case, and no report takes its number first (ReservedID). A draft keeps no material; its references are
// for the program to trace.
//
// It returns the Result, Refused with the draft's own refusals (contract.TicketDraft's Validate), those of the case
// it would open (cases.Open), or Duplicate for a number another case holds; and an error when it can't finish, as
// Wrap does.
func (in *Intake) Draft(ctx context.Context, draft contract.TicketDraft) (Result, error) {
	if err := ctx.Err(); err != nil {
		return Result{}, err
	}
	data, err := draft.MarshalJSON()
	if err != nil {
		return refusal(Result{}, err)
	}
	sum := sha256.Sum256(data)
	c := cases.Case{
		ID:      draftPrefix + hex.EncodeToString(sum[:]),
		Kind:    cases.Report,
		Subject: cases.Subject{Type: subjectTypeOf(draft.Subject.Type), Value: draft.Subject.Value},
		Reason:  draft.ReasonID,
		Class:   draft.Class,
	}
	if _, err := cases.Open(c, in.now(), nil); err != nil {
		return refusal(Result{}, err)
	}
	in.lock.Lock()
	defer in.lock.Unlock()
	result, isTaken, err := in.taken(ctx, Result{}, c)
	switch {
	case err != nil:
		return Result{}, err
	case isTaken:
		return in.joined(ctx, result, "", Origin{})
	}
	weighed, rules, err := in.holding.look(ctx, "", c.Subject, Origin{})
	if err != nil {
		return Result{}, err
	}
	result, err = in.open(ctx, result, c)
	if err != nil {
		return Result{}, err
	}
	result.Hold = in.holding.decide(weighed, rules, result.Case, true)
	return result, nil
}

// takeEvent takes a report event: one a wrap held, or a public one, whose signature it verifies first. It reads the
// catalogue once, for the whole report, and takes nothing while it gives no reason.
func (in *Intake) takeEvent(ctx context.Context, event nostr.Event, from Origin, isPublic bool) (Result, error) {
	catalogue := in.catalogue()
	if len(catalogue.Reasons) == 0 {
		return Result{}, ErrNoCatalogue
	}
	report, err := ParseReport(event)
	if err != nil {
		return refusal(Result{}, err)
	}
	result := Result{Report: report}
	if isPublic {
		if err := event.Verify(); err != nil {
			return refusal(result, err)
		}
	}
	result, err = in.takeReport(ctx, catalogue, result, event, from)
	if err != nil {
		return Result{}, err
	}
	result.Update = updateOf(result)
	return result, nil
}

// takeReport takes the report result holds, whose event is event, by the key that made it (Report.From), as a wrap's
// seal or a public report's signature proved, against catalogue. from is where it came from.
func (in *Intake) takeReport(ctx context.Context, catalogue Catalogue, result Result, event nostr.Event,
	from Origin) (Result, error) {
	report := result.Report
	switch {
	case report.ID == "":
		return refused(result, NoReportID), nil
	case !isPlainName(report.ID):
		return refused(result, NotPlainID), nil
	case strings.HasPrefix(report.ID, draftPrefix):
		return refused(result, ReservedID), nil
	case report.Reason == "":
		return refused(result, NoReason), nil
	case !in.evidence.admits(report.Evidence):
		return refused(result, TooMuchEvidence), nil
	}
	reason, isGiven := catalogue.Reason(report.Reason)
	switch {
	case !isGiven:
		return refused(result, UnknownReason), nil
	case !reason.Covers(report.Subject.Kind):
		return refused(result, WrongSubject), nil
	case reason.Anonymous && report.Contact != "":
		return refused(result, ContactOnAnonymous), nil
	}
	var reporter Reporter
	if !reason.Anonymous {
		reporter = Reporter{Key: report.From, Contact: report.Contact}
	}
	c := cases.Case{ID: report.ID, Kind: cases.Report, Subject: report.Subject.Case(), Reason: report.Reason,
		Class: reason.ClockID}
	if _, err := cases.Open(c, in.now(), nil); err != nil {
		return refusal(result, err)
	}
	if wait, isTaken := in.limits.take(report.From, from); !isTaken {
		result = refused(result, RateLimited)
		result.RetryAfter = wait
		return result, nil
	}
	record, _ := event.MarshalJSON()
	in.lock.Lock()
	defer in.lock.Unlock()
	return in.openReport(ctx, result, c, record, reporter, from)
}

// openReport opens c, the case of the report result holds, keeping record, the report as it came, as its evidence,
// and reporter, how to reach the person who made it, as its reporter: unless a case holds c's number already (taken),
// or the report repeats an earlier one (Repeats). reporter is the zero Reporter for a report that keeps none, as one
// for an anonymous reason, which the repeats and the holds then know nothing of either. from is where the report
// came from. It looks up what the holds weigh the case by before it keeps or opens anything, so records that fail
// leave nothing behind. The caller holds the lock.
func (in *Intake) openReport(ctx context.Context, result Result, c cases.Case, record []byte, reporter Reporter,
	from Origin) (Result, error) {
	result, isTaken, err := in.taken(ctx, result, c)
	switch {
	case err != nil:
		return Result{}, err
	case isTaken:
		return in.joined(ctx, result, reporter.Key, from)
	}
	now := in.now()
	repeat := in.repeats.keyOf(reporter.Key, c.Subject, c.Reason)
	if number, isRepeat := in.repeats.first(repeat, now); isRepeat {
		first, found, err := in.cases.Find(ctx, number)
		if err != nil {
			return Result{}, err
		}
		if found {
			result.Outcome, result.Case, result.Number = Repeated, first, number
			return result, nil
		}
	}
	weighed, rules, err := in.holding.look(ctx, reporter.Key, c.Subject, from)
	if err != nil {
		return Result{}, err
	}
	if c, err = in.keep(ctx, c, record, reporter); err != nil {
		return Result{}, err
	}
	result, err = in.open(ctx, result, c)
	if err != nil {
		return Result{}, err
	}
	in.repeats.remember(repeat, result.Number, now)
	result.Hold = in.holding.decide(weighed, rules, result.Case, true)
	return result, nil
}

// keep keeps c's material in the sealed store and gives c its references: record, the report as it came, as its
// evidence; then reporter, as its reporter, unless it's the zero Reporter. The error is the store's.
func (in *Intake) keep(ctx context.Context, c cases.Case, record []byte, reporter Reporter) (cases.Case, error) {
	ref, err := in.material.Keep(ctx, ReportMaterial, record)
	if err != nil {
		return cases.Case{}, err
	}
	c.Evidence = []cases.SealedRef{ref}
	if reporter == (Reporter{}) {
		return c, nil
	}
	written, err := json.Marshal(reporter)
	if err != nil {
		return cases.Case{}, err
	}
	if c.Reporter, err = in.material.Keep(ctx, ReporterMaterial, written); err != nil {
		return cases.Case{}, err
	}
	return c, nil
}

// joined gives result, when it's of a report or draft that joined its case, the hold the program may still owe that
// case, as when it stopped before it was done: weighed again while the case stands received or acknowledged, as no
// hold has run yet. reporter and from are as look takes them. It gives any other result as it is; the error is the
// records'.
func (in *Intake) joined(ctx context.Context, result Result, reporter string, from Origin) (Result, error) {
	if result.Outcome != Joined {
		return result, nil
	}
	if state := result.Case.State(); state != cases.Received && state != cases.Acknowledged {
		return result, nil
	}
	weighed, rules, err := in.holding.look(ctx, reporter, result.Case.Subject, from)
	if err != nil {
		return Result{}, err
	}
	result.Hold = in.holding.decide(weighed, rules, result.Case, false)
	return result, nil
}

// taken checks whether a case holds the ticket number of c, a case not yet opened (AR21), and gives the result when
// one does: Joined with that case when it's c's own (isOwn), and Refused with Duplicate when it's another's; and
// result as it is when none does. c is of result.Report, or of a draft when that's the zero Report. The error is the
// stores', or one for a record a case keeps that isn't a report.
func (in *Intake) taken(ctx context.Context, result Result, c cases.Case) (Result, bool, error) {
	number := cases.TicketNumberOf(c.ID)
	held, found, err := in.cases.Find(ctx, number)
	switch {
	case err != nil:
		return Result{}, false, err
	case !found:
		return result, false, nil
	}
	isOwn, err := in.isOwn(ctx, held, c, result.Report)
	switch {
	case err != nil:
		return Result{}, false, err
	case !isOwn:
		return refused(result, Duplicate), true, nil
	}
	result.Outcome, result.Case, result.Number = Joined, held, number
	return result, true, nil
}

// isOwn reports whether held, the case under c's ticket number, is c's own. For a draft, whose report is the zero
// Report, it's the case of the same draft: of the same ID, which is the draft's hash, and holding no evidence. For a
// report, it's the case of the same report: of the same ID, about the same subject, and holding as its first
// evidence a report the same key made with the same record (Report.RecordDigest), as one the reporter's device sends
// again is, whether wrapped anew, or mined and signed anew, as its proof of work asks (NIP-13). Its ID or its
// signature may differ, and tags the record leaves out, such as a nonce. The error is the store's, or one for a
// record held keeps that isn't a report.
func (in *Intake) isOwn(ctx context.Context, held, c cases.Case, report Report) (bool, error) {
	switch {
	case held.ID != c.ID:
		return false, nil
	case report.ID == "":
		return len(held.Evidence) == 0, nil
	case held.Subject != c.Subject || len(held.Evidence) == 0:
		return false, nil
	}
	kept, err := in.material.Read(ctx, held.Evidence[0], cases.TicketNumberOf(held.ID))
	if err != nil {
		return false, err
	}
	first, err := readKept(kept)
	if err != nil {
		return false, err
	}
	return first.From == report.From && first.RecordDigest() == report.RecordDigest(), nil
}

// open opens c and gives the result Opened with it.
func (in *Intake) open(ctx context.Context, result Result, c cases.Case) (Result, error) {
	opened, err := in.cases.Open(ctx, c)
	if err != nil {
		return Result{}, err
	}
	result.Outcome, result.Case, result.Number = Opened, opened, cases.TicketNumberOf(opened.ID)
	return result, nil
}

// refused is result refused with problem.
func refused(result Result, problem strict.Problem) Result {
	result.Outcome, result.Problem = Refused, problem
	return result
}

// refusal is result refused with the problem err names, when it names one, or else the error itself.
func refusal(result Result, err error) (Result, error) {
	if problem, isRefusal := problemOf(err); isRefusal {
		return refused(result, problem), nil
	}
	return Result{}, err
}

// problemOf returns the problem err names, and whether it names one: a strict.Problem, or the first refusal of a
// strict.Errors.
func problemOf(err error) (strict.Problem, bool) {
	var problem strict.Problem
	if errors.As(err, &problem) {
		return problem, true
	}
	var refusals strict.Errors
	if errors.As(err, &refusals) && len(refusals) > 0 {
		return refusals[0].Problem, true
	}
	return "", false
}

// subjectTypeOf is the type of a case's subject a draft's reference names.
func subjectTypeOf(t contract.RefType) cases.SubjectType {
	switch t {
	case contract.RefEvent:
		return cases.SubjectEvent
	case contract.RefAddress:
		return cases.SubjectAddress
	case contract.RefBlob:
		return cases.SubjectBlob
	}
	return cases.SubjectKey
}

// isPlainName reports whether text is 1 to 128 ASCII letters, digits, and - _ . or :, as a case store keeps the
// names it keeps for good: no space or @, so it can't carry a contact, an address or a message by mistake.
func isPlainName(text string) bool {
	if len(text) == 0 || len(text) > 128 {
		return false
	}
	for _, c := range []byte(text) {
		isLetter := c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z'
		if !isLetter && (c < '0' || c > '9') && c != '-' && c != '_' && c != '.' && c != ':' {
			return false
		}
	}
	return true
}
