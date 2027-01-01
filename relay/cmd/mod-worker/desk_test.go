package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"iter"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/banfile"
	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/control"
	"github.com/noidme-git/NamusKit/relay/executor"
	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/intake"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/rights"
	"github.com/noidme-git/NamusKit/relay/sealed"
	"github.com/noidme-git/NamusKit/relay/staff"
)

// member is the member of staff the desk's tests give orders as, as the stores name them.
const member = "staff:7f3a"

// withPolicy runs the write policy beside the worker: its hold store is what a hold and an approval need.
func withPolicy() edit {
	return edit{"instance.json", []string{`"modules": [`,
		`"modules": [{"module": "policy", "data": "/srv/relay/policy", "profile": "policy.json"}, `}}
}

// withBlobs runs the blob server beside the worker: its owner records are what a vanishing asks of the blobs a key
// owns.
func withBlobs() edit {
	return edit{"instance.json", []string{`"modules": [`, `"modules": [{"module": "blob", "data": "/srv/relay/blob", ` +
		`"port": 7781, "apps": [{"name": "sample", "profile": "blob.json"}]}, `}}
}

// withSearch runs the search relay beside the worker, which a takedown evicts what it removes from.
func withSearch() edit {
	return edit{"instance.json", []string{`"modules": [`,
		`"modules": [{"module": "search", "data": "/srv/relay/search", "profile": "search.json", "port": 7780, ` +
			`"clientAddressHeader": "x-client-address"}, `}}
}

// searchAt gives the worker the search relay's control socket, at the path socket.
func searchAt(socket string) edit {
	return edit{"mod-worker.json", []string{`"drafts": `, `"search": "` + socket + `", "drafts": `}}
}

// fakePlans stands in for the worker's executor as the desk uses it: it records each plan it's given to run, gives
// the runs a test set for a case, and, while release is set, holds each run until release is closed, sending its
// context on running first.
type fakePlans struct {
	lock    sync.Mutex
	runs    []executor.RunTimes
	ran     []plans.Plan
	by      []casejournal.Actor // who ordered each plan ran, in order
	err     error
	release chan struct{}
	running chan context.Context
}

// RunBy records plan and by, and returns err once release, when set, is closed.
func (f *fakePlans) RunBy(ctx context.Context, plan plans.Plan, by casejournal.Actor) error {
	f.lock.Lock()
	f.ran = append(f.ran, plan)
	f.by = append(f.by, by)
	release, running, err := f.release, f.running, f.err
	f.lock.Unlock()
	if running != nil {
		running <- ctx
	}
	if release != nil {
		select {
		case <-release:
		case <-ctx.Done():
			return ctx.Err()
		}
	}
	return err
}

// Times gives the runs set for the case numbered n.
func (f *fakePlans) Times(n cases.TicketNumber) ([]executor.RunTimes, error) {
	f.lock.Lock()
	defer f.lock.Unlock()
	var runs []executor.RunTimes
	for _, run := range f.runs {
		if run.Plan.Ticket == n.String() {
			runs = append(runs, run)
		}
	}
	return runs, nil
}

// plans are the plans given to run, in order.
func (f *fakePlans) plans() []plans.Plan {
	f.lock.Lock()
	defer f.lock.Unlock()
	return slices.Clone(f.ran)
}

// orderedBy is who ordered each plan run, in order.
func (f *fakePlans) orderedBy() []casejournal.Actor {
	f.lock.Lock()
	defer f.lock.Unlock()
	return slices.Clone(f.by)
}

// fakeVanisher stands in for the worker's rights as the desk carries out a request to vanish: it records each
// request, and gives ticket.
type fakeVanisher struct {
	lock     sync.Mutex
	requests []nostr.Event
	ticket   cases.TicketNumber
}

// Vanish records request.
func (f *fakeVanisher) Vanish(_ context.Context, request nostr.Event) (cases.TicketNumber, error) {
	f.lock.Lock()
	defer f.lock.Unlock()
	f.requests = append(f.requests, request)
	return f.ticket, nil
}

// deskOf is the desk of r's worker, its plans run on the test's context by book; and what counts its runs.
func deskOf(t *testing.T, r *running, book planBook) (*desk, *sync.WaitGroup) {
	t.Helper()
	runs := &sync.WaitGroup{}
	d := r.opened.deskOn(t.Context(), runs)
	if book != nil {
		d.plans = book
	}
	t.Cleanup(runs.Wait)
	return d, runs
}

// openCase opens c in r's case journal, as one of the worker's modules does, moves it through states, and returns its
// file.
func openCase(t *testing.T, r *running, c cases.Case, states ...cases.State) casejournal.CaseFile {
	t.Helper()
	file, err := r.opened.book.OpenCase(c, "system:test")
	if err != nil {
		t.Fatalf("OpenCase: %v", err)
	}
	for _, state := range states {
		if file, err = r.opened.book.Apply(file.Number, casejournal.Move(state), "system:test"); err != nil {
			t.Fatalf("a move to %s: %v", state, err)
		}
	}
	return file
}

// report is a report, under id, about subject, for scam, with the report and its reporter's contact sealed in r's
// sealed store as intake seals them.
func report(t *testing.T, r *running, id string, subject cases.Subject) cases.Case {
	t.Helper()
	text, err := r.opened.material.Put(intake.ReportMaterial, []byte(`{"text":"Asked me to pay outside the app"}`))
	if err != nil {
		t.Fatal(err)
	}
	contact, err := r.opened.material.Put(intake.ReporterMaterial, []byte(`{"key":"`+nostrtestKey("reporter")+`"}`))
	if err != nil {
		t.Fatal(err)
	}
	return cases.Case{ID: id, Kind: cases.Report, Subject: subject, Reason: scamReason, Class: standard,
		Reporter: cases.SealedRef(contact), Evidence: []cases.SealedRef{cases.SealedRef(text)}}
}

// The subjects the desk's tests' cases are about: a seller's listing, by its address, and one event.
func listing() cases.Subject {
	return cases.Subject{Type: cases.SubjectAddress, Value: "30402:" + nostrtestKey("seller") + ":bicycle"}
}

func anEvent() cases.Subject {
	return cases.Subject{Type: cases.SubjectEvent, Value: strings.Repeat("e1", 32)}
}

// Photos a hold quarantined.
var (
	photoA = strings.Repeat("a1", 32)
	photoB = strings.Repeat("b2", 32)
)

// holdRun is the run of c's hold of events, with photos quarantined, as the executor records it once it's done.
func holdRun(t *testing.T, r *running, c cases.Case, events []string, photos ...string) executor.RunTimes {
	t.Helper()
	var quarantined []plans.Photo
	for _, hash := range photos {
		quarantined = append(quarantined, plans.Photo{Hash: hash})
	}
	plan, err := plans.Hold{Case: c, Events: events, Photos: quarantined}.Plan(r.opened.worker.instance)
	if err != nil {
		t.Fatalf("the hold's plan: %v", err)
	}
	times := make([]executor.StepTimes, len(plan.Steps))
	for index := range times {
		at := start.Add(time.Duration(index) * time.Second)
		times[index] = executor.StepTimes{Started: at, Done: at}
	}
	return executor.RunTimes{Number: 1, Plan: plan, Steps: times}
}

// orderLines are the lines of the worker's record of the staff's orders, after its header.
func orderLines(t *testing.T, r *running) []string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(r.dir, "data", staffFolder, ordersFile))
	if err != nil {
		t.Fatal(err)
	}
	return strings.Split(strings.TrimSpace(string(data)), "\n")[1:]
}

// kinds are the kinds of plan's steps, in order.
func kinds(plan plans.Plan) []plans.Kind {
	var found []plans.Kind
	for _, step := range plan.Steps {
		found = append(found, step.Kind)
	}
	return found
}

// stepOf is plan's first step of kind, and whether it has one.
func stepOf(plan plans.Plan, kind plans.Kind) (plans.Step, bool) {
	for _, step := range plan.Steps {
		if step.Kind == kind {
			return step, true
		}
	}
	return plans.Step{}, false
}

// TestTheQueueNamesItsCasesByTicketAlone: the queue gives the cases awaiting a decision, the soonest due first, each
// by its ticket number, with its kind, state, reason, class, when it opened and the promise that places it, and only
// its subject's type, never what it's about; a decided case isn't in it, and a state asks for that state's cases. A
// read of the queue is no order, so nothing is recorded.
func TestTheQueueNamesItsCasesByTicketAlone(t *testing.T) {
	r := openTestWorker(t)
	d, _ := deskOf(t, r, &fakePlans{})
	reviewing := openCase(t, r, report(t, r, "report-queue-1", listing()), cases.Acknowledged, cases.Reviewing)
	r.clock.Advance(time.Hour)
	received := openCase(t, r, report(t, r, "report-queue-2", anEvent()))
	openCase(t, r, report(t, r, "report-queue-3", anEvent()), cases.Acknowledged, cases.Decided)

	queue, err := d.Queue(t.Context(), member, staff.Query{})
	if err != nil {
		t.Fatalf("Queue: %v", err)
	}
	want := []staff.Queued{
		{Ticket: received.Number, Kind: cases.Report, State: cases.Received, Subject: cases.SubjectEvent,
			Reason: scamReason, Class: standard, Opened: start.Add(time.Hour).Unix(), Promise: cases.Acknowledgement,
			Due: start.Add(25 * time.Hour).Unix()},
		{Ticket: reviewing.Number, Kind: cases.Report, State: cases.Reviewing, Subject: cases.SubjectAddress,
			Reason: scamReason, Class: standard, Opened: start.Unix(), Promise: cases.Resolution,
			Due: start.Add(15 * 24 * time.Hour).Unix()},
	}
	if !slices.Equal(queue, want) {
		t.Errorf("the queue is\n%+v\nwant\n%+v", queue, want)
	}
	if queue, err := d.Queue(t.Context(), member, staff.Query{State: cases.Reviewing}); err != nil || len(queue) != 1 ||
		queue[0].Ticket != reviewing.Number {
		t.Errorf("the queue of cases under review is %+v (%v), want the one case", queue, err)
	}
	if lines := orderLines(t, r); len(lines) != 0 {
		t.Errorf("the record of orders holds %q, want nothing for a read of the queue", lines)
	}
}

// TestShowGivesOneCaseInFull: show gives a case with what it's about, its reason and class, its evidence by
// reference, its due times, its trail, its traces and staff queue, and each plan run for it with its steps' times; it
// says whether the reporter left a way to reach them, but never gives it, and never the case's raw ID.
func TestShowGivesOneCaseInFull(t *testing.T) {
	r := openTestWorker(t, withPolicy())
	c := report(t, r, "report-show", anEvent())
	file := openCase(t, r, c, cases.Acknowledged, cases.Held)
	run := holdRun(t, r, file.Case, []string{anEvent().Value})
	d, _ := deskOf(t, r, &fakePlans{runs: []executor.RunTimes{run}})

	view, err := d.Show(t.Context(), member, file.Number)
	if err != nil {
		t.Fatalf("Show: %v", err)
	}
	if view.Ticket != file.Number || view.Subject != (staff.Subject{Type: cases.SubjectEvent, Value: anEvent().Value}) ||
		view.Reason != scamReason || view.Class != standard || !view.Reporter ||
		!slices.Equal(view.Evidence, c.Evidence) || view.Due.Resolve != start.Add(15*24*time.Hour).Unix() {
		t.Errorf("show gave %+v", view)
	}
	if len(view.Trail) != 3 || view.Trail[2] != (staff.TrailStep{State: cases.Held, At: start.Unix()}) {
		t.Errorf("the trail is %+v, want received, acknowledged and held", view.Trail)
	}
	if len(view.Runs) != 1 || view.Runs[0].Why != scamReason || len(view.Runs[0].Steps) != len(run.Plan.Steps) ||
		view.Runs[0].Steps[1] != (staff.RunStep{Kind: plans.KindHold, Started: start.Add(time.Second).Unix(),
			Done: start.Add(time.Second).Unix()}) {
		t.Errorf("the runs are %+v, want the hold's, step by step", view.Runs)
	}
	shown := fmt.Sprintf("%+v", view)
	if strings.Contains(shown, "report-show") || strings.Contains(shown, string(c.Reporter)) {
		t.Errorf("show gave the case's raw ID or its reporter's contact: %s", shown)
	}
}

// TestApprovePutsBackTheEventsTheWorkerHeld: approving a held case plans its hold's undoing, from the hold the
// executor ran: the held events' bans lifted, and the bans of the photos the hold quarantined that no other case
// bans now, the events imported as their authors signed them, released from the hold store, the reporter told, and
// the case decided. The order is recorded, with its member, before it runs, and counted.
func TestApprovePutsBackTheEventsTheWorkerHeld(t *testing.T) {
	r := openTestWorker(t, withPolicy())
	file := openCase(t, r, report(t, r, "report-approve", anEvent()), cases.Acknowledged, cases.Held)
	book := &fakePlans{runs: []executor.RunTimes{holdRun(t, r, file.Case, []string{anEvent().Value}, photoA,
		photoB)}}
	err := banfile.NewWriter(filepath.Join(r.dir, "bans"), nil).Append(
		bans.Entry{Subject: bans.Hash, Value: photoA, Why: scamReason, Ticket: file.Number.String(), At: start},
		bans.Entry{Subject: bans.Hash, Value: photoB, Why: scamReason, Ticket: "R-OTHER", At: start})
	if err != nil {
		t.Fatal(err)
	}
	r.clock.Advance(2 * time.Second) // the ban list is looked at again at most once a second
	d, _ := deskOf(t, r, book)

	if err := d.Approve(t.Context(), member, file.Number); err != nil {
		t.Fatalf("Approve: %v", err)
	}
	ran := book.plans()
	if len(ran) != 1 {
		t.Fatalf("%d plans ran, want the approval's", len(ran))
	}
	plan := ran[0]
	wantKinds := []plans.Kind{plans.KindUndeny, plans.KindImport, plans.KindRelease, plans.KindNotifyReporter,
		plans.KindMove}
	if plan.Ticket != file.Number.String() || plan.Why != scamReason || !slices.Equal(kinds(plan), wantKinds) {
		t.Fatalf("the plan is %s for %s, steps %v; want %v", plan.Ticket, plan.Why, kinds(plan), wantKinds)
	}
	lifted := []plans.Ban{{Type: bans.Held, Value: anEvent().Value}, {Type: bans.Hash, Value: photoA}}
	if !slices.Equal(plan.Steps[0].Bans, lifted) || !slices.Equal(plan.Steps[1].Events, []string{anEvent().Value}) ||
		plan.Steps[4].To != cases.Decided {
		t.Errorf("the plan lifts %+v, imports %v and moves to %s; want the event's held ban and the photo only this "+
			"case bans, the event, and decided", plan.Steps[0].Bans, plan.Steps[1].Events, plan.Steps[4].To)
	}
	want := fmt.Sprintf(`{"at":%d,"by":"staff:7f3a","op":"approve","ticket":"%s"}`, r.clock.Now().Unix(),
		file.Number)
	if lines := orderLines(t, r); !slices.Equal(lines, []string{want}) {
		t.Errorf("the record of orders holds %q, want %q", lines, want)
	}
	if r.tally.of("staff.orders") != 1 || r.tally.of("staff.failed") != 0 {
		t.Errorf("counted %d orders and %d failed, want one order", r.tally.of("staff.orders"),
			r.tally.of("staff.failed"))
	}
}

// TestApproveAndRejectTakeOnlyACaseTheWorkerHeld: approving or rejecting a case that isn't held, one the worker held
// with no hold of its own on record, or no case, is refused in words, and nothing runs; each order is still recorded,
// as given, and counted as failed.
func TestApproveAndRejectTakeOnlyACaseTheWorkerHeld(t *testing.T) {
	r := openTestWorker(t, withPolicy())
	book := &fakePlans{}
	d, _ := deskOf(t, r, book)
	acknowledged := openCase(t, r, report(t, r, "report-acknowledged", anEvent()), cases.Acknowledged)
	unrecorded := openCase(t, r, report(t, r, "report-unrecorded", anEvent()), cases.Acknowledged, cases.Held)
	tests := []struct {
		number cases.TicketNumber
		want   error
	}{
		{acknowledged.Number, notHeld},
		{unrecorded.Number, noHold},
		{cases.TicketNumberOf("no such report"), noCase},
	}
	for _, test := range tests {
		if err := d.Approve(t.Context(), member, test.number); !errors.Is(err, test.want) {
			t.Errorf("Approve(%s) = %v, want %v", test.number, err, test.want)
		}
		if err := d.Reject(t.Context(), member, test.number, scamReason); !errors.Is(err, test.want) {
			t.Errorf("Reject(%s) = %v, want %v", test.number, err, test.want)
		}
	}
	if ran := book.plans(); len(ran) != 0 {
		t.Errorf("%d plans ran, want none", len(ran))
	}
	if lines := orderLines(t, r); len(lines) != 2*len(tests) {
		t.Errorf("the record of orders holds %d lines, want each order given", len(lines))
	}
	if r.tally.of("staff.failed") != 2*len(tests) || r.tally.of("staff.orders") != 0 {
		t.Errorf("counted %d failed and %d orders, want each failed", r.tally.of("staff.failed"),
			r.tally.of("staff.orders"))
	}
}

// TestRejectRefusesTheHeldEventsForAReason: rejecting a held case takes down what it's about for the reason the
// member gives, a reason of the operator's catalogue: the held events are banned and released from the hold store,
// the reporter told, and the case decided. A reason the catalogue doesn't give is refused, and nothing runs.
func TestRejectRefusesTheHeldEventsForAReason(t *testing.T) {
	r := openTestWorker(t, withPolicy())
	c := report(t, r, "report-reject", anEvent())
	c.Reason = "spam" // the reporter's reason, which a member's decision may change
	file := openCase(t, r, c, cases.Acknowledged, cases.Held)
	book := &fakePlans{runs: []executor.RunTimes{holdRun(t, r, file.Case, []string{anEvent().Value})}}
	d, _ := deskOf(t, r, book)

	if err := d.Reject(t.Context(), member, file.Number, "fraud.other"); !errors.Is(err, notCatalogued) {
		t.Errorf("Reject for a reason the catalogue doesn't give = %v, want %v", err, notCatalogued)
	}
	if err := d.Reject(t.Context(), member, file.Number, scamReason); err != nil {
		t.Fatalf("Reject: %v", err)
	}
	ran := book.plans()
	if len(ran) != 1 {
		t.Fatalf("%d plans ran, want the rejection's alone", len(ran))
	}
	plan := ran[0]
	deny, _ := stepOf(plan, plans.KindDeny)
	release, released := stepOf(plan, plans.KindRelease)
	if plan.Why != scamReason || !slices.Contains(deny.Bans, plans.Ban{Type: bans.Event, Value: anEvent().Value}) ||
		!released || !slices.Equal(release.Events, []string{anEvent().Value}) ||
		plan.Steps[len(plan.Steps)-1].Kind != plans.KindMove || plan.Steps[len(plan.Steps)-1].To != cases.Decided {
		t.Errorf("the plan is for %s with steps %+v; want the event banned and released for scam, and the case "+
			"decided", plan.Why, plan.Steps)
	}
	want := fmt.Sprintf(`{"at":%d,"by":"staff:7f3a","op":"reject","ticket":"%s","why":"scam"}`,
		r.clock.Now().Unix(), file.Number)
	if lines := orderLines(t, r); len(lines) != 2 || lines[1] != want {
		t.Errorf("the record of orders holds %q, want the second %q", lines, want)
	}
}

// TestTakedownTakesDownWhatTheCaseIsAbout: a takedown of a case about a listing bans its address, and its seller's key
// when the member asks, deletes every version at the address, tells the seller and the reporter, and decides the
// case, for the reason the member gives, which it needs. A takedown for no reason, one of a case not yet
// acknowledged, which can't be decided, and a ban of an author whose key isn't known are refused, in words, and
// nothing runs.
func TestTakedownTakesDownWhatTheCaseIsAbout(t *testing.T) {
	r := openTestWorker(t)
	book := &fakePlans{}
	d, _ := deskOf(t, r, book)
	file := openCase(t, r, report(t, r, "report-takedown", listing()), cases.Acknowledged)
	received := openCase(t, r, report(t, r, "report-received", listing()))
	unknown := openCase(t, r, report(t, r, "report-unknown", anEvent()), cases.Acknowledged)

	if err := d.Takedown(t.Context(), member, file.Number, "", true); !errors.Is(err, notCatalogued) {
		t.Errorf("Takedown for no reason = %v, want %v", err, notCatalogued)
	}
	if err := d.Takedown(t.Context(), member, received.Number, scamReason, false); !errors.Is(err, notAwaiting) {
		t.Errorf("Takedown of a case not yet acknowledged = %v, want %v", err, notAwaiting)
	}
	if err := d.Takedown(t.Context(), member, unknown.Number, scamReason, true); err == nil ||
		err.Error() != string(plans.ErrNoAuthor) {
		t.Errorf("Takedown banning an author whose key isn't known = %v, want %q", err, plans.ErrNoAuthor)
	}
	if err := d.Takedown(t.Context(), member, file.Number, scamReason, true); err != nil {
		t.Fatalf("Takedown: %v", err)
	}
	ran := book.plans()
	if len(ran) != 1 {
		t.Fatalf("%d plans ran, want the takedown's alone", len(ran))
	}
	if by := book.orderedBy(); !slices.Equal(by, []casejournal.Actor{member}) {
		t.Errorf("the takedown ran as ordered by %q, want the member's", by)
	}
	plan, seller := ran[0], nostrtestKey("seller")
	deny, _ := stepOf(plan, plans.KindDeny)
	deleted, _ := stepOf(plan, plans.KindDeleteEvents)
	told, _ := stepOf(plan, plans.KindNotifyAuthor)
	if plan.Why != scamReason || !slices.Contains(deny.Bans, plans.Ban{Type: bans.Address, Value: listing().Value}) ||
		!slices.Contains(deny.Bans, plans.Ban{Type: bans.Key, Value: seller}) ||
		!slices.Equal(deleted.Addresses, []string{listing().Value}) || !slices.Equal(told.Keys, []string{seller}) ||
		plan.Steps[len(plan.Steps)-1].To != cases.Decided {
		t.Errorf("the plan is for %s with steps %+v; want the address and the seller banned, the address's "+
			"versions deleted, the seller told and the case decided", plan.Why, plan.Steps)
	}
}

// TestBanBansOneValueForTheCase: a ban is a plan of one step, which bans the value for the case, for the reason the
// member gives, which it needs; the record of the order names the ban's type and the reason, never its value.
func TestBanBansOneValueForTheCase(t *testing.T) {
	r := openTestWorker(t)
	book := &fakePlans{}
	d, _ := deskOf(t, r, book)
	file := openCase(t, r, report(t, r, "report-ban", listing()), cases.Acknowledged)
	seller := nostrtestKey("seller")

	for _, why := range []string{"fraud.other", ""} {
		if err := d.Ban(t.Context(), member, file.Number, why, staff.Ban{Type: bans.Key, Value: seller}); !errors.Is(
			err, notCatalogued) {
			t.Errorf("Ban for %q, a reason the catalogue doesn't give = %v, want %v", why, err, notCatalogued)
		}
	}
	if err := d.Ban(t.Context(), member, file.Number, scamReason, staff.Ban{Type: bans.Key, Value: seller}); err != nil {
		t.Fatalf("Ban: %v", err)
	}
	want := plans.Plan{Ticket: file.Number.String(), Why: scamReason,
		Steps: []plans.Step{{Kind: plans.KindDeny, Bans: []plans.Ban{{Type: bans.Key, Value: seller}}}}}
	if ran := book.plans(); len(ran) != 1 || ran[0].Ticket != want.Ticket || ran[0].Why != want.Why ||
		len(ran[0].Steps) != 1 || ran[0].Steps[0].Kind != plans.KindDeny ||
		!slices.Equal(ran[0].Steps[0].Bans, want.Steps[0].Bans) {
		t.Errorf("the plans run are %+v, want %+v", ran, want)
	}
	lines := orderLines(t, r)
	wantLine := fmt.Sprintf(`{"at":%d,"by":"staff:7f3a","op":"ban","ticket":"%s","why":"scam","ban":"key"}`,
		r.clock.Now().Unix(), file.Number)
	if len(lines) != 3 || lines[2] != wantLine || strings.Contains(strings.Join(lines, "\n"), seller) {
		t.Errorf("the record of orders holds %q, want the third %q, and no key", lines, wantLine)
	}
}

// TestVanishCarriesOutTheRequest: a request to vanish goes to the worker's rights, which carry it out, and the answer
// is the ticket number of its case; the record of the order names the request by its ID.
func TestVanishCarriesOutTheRequest(t *testing.T) {
	r := openTestWorker(t)
	d, _ := deskOf(t, r, &fakePlans{})
	vanisher := &fakeVanisher{ticket: cases.TicketNumberOf("vanish")}
	d.rights = vanisher
	request, err := nostrtest.NewSigner("vanisher").Sign(t.Context(), nostr.Event{CreatedAt: start.Unix(), Kind: 62,
		Tags: [][]string{{"relay", "ALL_RELAYS"}}})
	if err != nil {
		t.Fatal(err)
	}
	ticket, err := d.Vanish(t.Context(), member, request)
	if err != nil || ticket != vanisher.ticket {
		t.Fatalf("Vanish = %s, %v; want %s", ticket, err, vanisher.ticket)
	}
	if len(vanisher.requests) != 1 || vanisher.requests[0].ID != request.ID {
		t.Errorf("the rights were given %d requests, want the one", len(vanisher.requests))
	}
	want := fmt.Sprintf(`{"at":%d,"by":"staff:7f3a","op":"vanish","request":"%s"}`, r.clock.Now().Unix(), request.ID)
	if lines := orderLines(t, r); !slices.Equal(lines, []string{want}) {
		t.Errorf("the record of orders holds %q, want %q", lines, want)
	}
}

// TestTicketMovesOrRefersTheCaseAsTheMember: a ticket's order moves the case, or refers it to a staff queue, in the
// case journal by the member who gave it; a held case moves only by approve or reject, though it may be referred; and
// a move the states don't allow is refused in the case's own words.
func TestTicketMovesOrRefersTheCaseAsTheMember(t *testing.T) {
	r := openTestWorker(t)
	d, _ := deskOf(t, r, &fakePlans{})
	file := openCase(t, r, report(t, r, "report-ticket", listing()), cases.Acknowledged)
	held := openCase(t, r, report(t, r, "report-ticket-held", anEvent()), cases.Acknowledged, cases.Held)
	received := openCase(t, r, report(t, r, "report-ticket-received", anEvent()))
	journalPath := filepath.Join(r.dir, "data", casesFolder, casesFile)

	if err := d.Ticket(t.Context(), member, file.Number, staff.Change{To: cases.Reviewing}); err != nil {
		t.Fatalf("a move: %v", err)
	}
	if line := lastLine(t, journalPath); line.Actor != member || line.Op != "move" {
		t.Errorf("the journal's last line is a %q by %q, want the move by the member", line.Op, line.Actor)
	}
	if err := d.Ticket(t.Context(), member, file.Number, staff.Change{Queue: "queue.officer"}); err != nil {
		t.Fatalf("a referral: %v", err)
	}
	if got, _ := r.opened.book.Get(file.Number); got.Case.State() != cases.Reviewing || got.Queue != "queue.officer" {
		t.Errorf("the case stands %s in the queue %q, want reviewing in queue.officer", got.Case.State(), got.Queue)
	}
	if err := d.Ticket(t.Context(), member, held.Number, staff.Change{To: cases.Decided}); !errors.Is(err, heldCase) {
		t.Errorf("a move of a held case = %v, want %v", err, heldCase)
	}
	if err := d.Ticket(t.Context(), member, held.Number, staff.Change{Queue: "queue.officer"}); err != nil {
		t.Errorf("a referral of a held case: %v", err)
	}
	if err := d.Ticket(t.Context(), member, received.Number, staff.Change{To: cases.Decided}); !errors.Is(err,
		cases.NotAMove) {
		t.Errorf("a move the states don't allow = %v, want %v", err, cases.NotAMove)
	}
}

// journalLine is a line of the case journal, as the tests read it.
type journalLine struct {
	Actor string `json:"actor"`
	Op    string `json:"op"`
}

// lastLine is the case journal's last line but its checkpoints.
func lastLine(t *testing.T, path string) journalLine {
	t.Helper()
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	written := strings.Split(strings.TrimSpace(string(data)), "\n")
	for index := len(written) - 1; index > 0; index-- {
		var line journalLine
		if err := json.Unmarshal([]byte(written[index]), &line); err != nil {
			t.Fatal(err)
		}
		if line.Op != "checkpoint" {
			return line
		}
	}
	t.Fatal("the journal holds no change")
	return journalLine{}
}

// TestEvidenceIsReadForItsCaseAlone: a member reads a piece of a case's evidence by its reference, and the sealed
// store records the read, by the member, for the case; material the operator keeps for the law comes out sealed to
// the evidence key; and a reference the case doesn't hold as evidence, its reporter's contact or another case's
// evidence, is refused.
func TestEvidenceIsReadForItsCaseAlone(t *testing.T) {
	r := openTestWorker(t)
	d, _ := deskOf(t, r, &fakePlans{})
	c := report(t, r, "report-evidence", listing())
	file := openCase(t, r, c, cases.Acknowledged)
	other := openCase(t, r, report(t, r, "report-evidence-other", listing()))

	evidence, err := d.Evidence(t.Context(), member, file.Number, c.Evidence[0])
	if err != nil {
		t.Fatalf("Evidence: %v", err)
	}
	if evidence.Ref != c.Evidence[0] || string(evidence.Material) != `{"text":"Asked me to pay outside the app"}` ||
		evidence.Sealed != nil {
		t.Errorf("the evidence is %+v, want the report's material", evidence)
	}
	trail, err := r.opened.material.Trail(sealed.Ref(c.Evidence[0]))
	if err != nil {
		t.Fatal(err)
	}
	if last := trail[len(trail)-1]; last.Op != sealed.OpRead || last.By != member ||
		last.Reason != readReason(file.Number) {
		t.Errorf("the sealed store's last record of the evidence is %+v, want the member's read for the case", last)
	}
	for _, ref := range []cases.SealedRef{c.Reporter, other.Case.Evidence[0]} {
		if _, err := d.Evidence(t.Context(), member, file.Number, ref); !errors.Is(err, notEvidence) {
			t.Errorf("Evidence of a reference the case doesn't hold as evidence = %v, want %v", err, notEvidence)
		}
	}

	record, err := r.opened.material.Put(rights.RegistrationRecord, []byte(`{"key":"`+nostrtestKey("seller")+`"}`))
	if err != nil {
		t.Fatal(err)
	}
	ordered := openCase(t, r, cases.Case{ID: "order-1", Kind: cases.Order, Subject: listing(), Reason: scamReason,
		Class: standard, Evidence: []cases.SealedRef{cases.SealedRef(record)}})
	kept, err := d.Evidence(t.Context(), member, ordered.Number, cases.SealedRef(record))
	if err != nil {
		t.Fatalf("Evidence of a record kept for the law: %v", err)
	}
	if kept.Kind != rights.RegistrationRecord || kept.At != start.Unix() || len(kept.Sealed) == 0 ||
		kept.Material != nil {
		t.Errorf("the record kept for the law is %+v, want it sealed, with its kind and when it was put", kept)
	}
}

// TestAPlanOutlastsTheSessionThatOrderedIt: a plan runs on the worker's own context, not the session's, so a session
// that ends while its order's plan runs gets the end of its context, and the plan goes on to its end.
func TestAPlanOutlastsTheSessionThatOrderedIt(t *testing.T) {
	r := openTestWorker(t)
	book := &fakePlans{release: make(chan struct{}), running: make(chan context.Context, 1)}
	d, runs := deskOf(t, r, book)
	file := openCase(t, r, report(t, r, "report-long", listing()), cases.Acknowledged)
	session, end := context.WithCancel(t.Context())
	ordered := make(chan error, 1)
	go func() { ordered <- d.Takedown(session, member, file.Number, scamReason, false) }()
	run := <-book.running
	end()
	if err := <-ordered; !errors.Is(err, context.Canceled) {
		t.Errorf("the order whose session ended = %v, want the session's end", err)
	}
	if run.Err() != nil {
		t.Errorf("the plan's context ended with the session: %v", run.Err())
	}
	close(book.release)
	runs.Wait()
	if ran := book.plans(); len(ran) != 1 {
		t.Errorf("%d plans ran, want the takedown's", len(ran))
	}
}

// gatedSource is a source whose every read waits: it says on asked that it was asked, and gives what source has once
// letGo is closed.
type gatedSource struct {
	source follow.Source
	asked  chan struct{}
	letGo  chan struct{}
}

func (g gatedSource) Events(ctx context.Context, f nostr.Filter, live bool) (iter.Seq2[nostr.Event, error], error) {
	g.asked <- struct{}{}
	<-g.letGo
	return g.source.Events(ctx, f, live)
}

// TestADecisionOnACaseDecidedMeanwhileRunsNothing: a case decided refuses a second decision, even one the desk took
// while the case still awaited a decision: a takedown that waits for the relay's stored events while another member
// decides the case is refused, in words, and nothing of it runs, so it bans and tells no one after the decision.
func TestADecisionOnACaseDecidedMeanwhileRunsNothing(t *testing.T) {
	r := openTestWorker(t)
	d, _ := deskOf(t, r, nil)
	reads := gatedSource{source: r.source, asked: make(chan struct{}, 1), letGo: make(chan struct{})}
	d.stored = reads
	file := openCase(t, r, report(t, r, "report-decided-meanwhile", anEvent()), cases.Acknowledged)
	late := make(chan error, 1)
	go func() { late <- d.Takedown(t.Context(), member, file.Number, scamReason, false) }()
	<-reads.asked // the takedown found the case awaiting a decision, and reads what it's about
	if err := d.Ticket(t.Context(), "staff:9b2c", file.Number, staff.Change{To: cases.Decided}); err != nil {
		t.Fatalf("the other member's decision: %v", err)
	}
	close(reads.letGo)
	if err := <-late; !errors.Is(err, movedOn) {
		t.Errorf("the takedown of a case decided meanwhile = %v, want %v", err, movedOn)
	}
	if runs, err := r.opened.executor.Times(file.Number); err != nil || len(runs) != 0 {
		t.Errorf("the executor ran %d plans (%v), want none", len(runs), err)
	}
	if data, err := os.ReadFile(filepath.Join(r.dir, "bans")); len(data) > 0 || err != nil &&
		!errors.Is(err, os.ErrNotExist) {
		t.Errorf("the ban list holds %q (%v), want nothing", data, err)
	}
	if sent := r.publisher.events(); len(sent) != 0 {
		t.Errorf("%d notices were sent, want none", len(sent))
	}
}

// evictions is a search relay's index as its control socket changes it: it records each eviction it's given.
type evictions struct {
	lock  sync.Mutex
	given []contract.Eviction
}

// Evict records e.
func (v *evictions) Evict(_ context.Context, e contract.Eviction) error {
	v.lock.Lock()
	defer v.lock.Unlock()
	v.given = append(v.given, e)
	return nil
}

// TestATakedownEvictsWhatItRemovesFromSearch: on an instance that runs the search relay, whose control socket the
// configuration gives, a takedown runs to its end: what it removed is evicted from search there, and the case is
// decided.
func TestATakedownEvictsWhatItRemovesFromSearch(t *testing.T) {
	folder, err := os.MkdirTemp("", "search") // a socket's path fits in about a hundred bytes
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = os.RemoveAll(folder) })
	socket, search := filepath.Join(folder, "control.sock"), &evictions{}
	server, err := control.Listen(socket, control.Mux{Evicter: search}, control.Options{})
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	served := make(chan error, 1)
	go func() { served <- server.Serve(ctx) }()
	t.Cleanup(func() {
		cancel()
		if err := <-served; err != nil {
			t.Errorf("Serve: %v", err)
		}
	})
	r := openTestWorker(t, withSearch(), searchAt(socket))
	d, _ := deskOf(t, r, nil)
	file := openCase(t, r, report(t, r, "report-evicted", listing()), cases.Acknowledged)

	if err := d.Takedown(t.Context(), member, file.Number, scamReason, false); err != nil {
		t.Fatalf("Takedown: %v", err)
	}
	search.lock.Lock()
	defer search.lock.Unlock()
	if len(search.given) != 1 || !slices.Equal(search.given[0].Addresses, []string{listing().Value}) {
		t.Errorf("search was told to evict %+v, want the listing's address once", search.given)
	}
	if got, _ := r.opened.book.Get(file.Number); got.Case.State() != cases.Decided {
		t.Errorf("the case stands %s, want decided", got.Case.State())
	}
}

// TestAnOrderTheWorkerCantCarryOutYetRunsNothing: a takedown whose plan needs a service the worker has no way to
// reach, as its evict step needs a search relay whose control socket the configuration doesn't give, is refused whole
// by the executor, in words: nothing runs, and the case stands as it did.
func TestAnOrderTheWorkerCantCarryOutYetRunsNothing(t *testing.T) {
	r := openTestWorker(t, withSearch())
	d, _ := deskOf(t, r, nil)
	file := openCase(t, r, report(t, r, "report-unreachable", listing()), cases.Acknowledged)
	if err := d.Takedown(t.Context(), member, file.Number, scamReason, false); !errors.Is(err, noTarget) {
		t.Fatalf("Takedown = %v, want %v", err, noTarget)
	}
	if got, _ := r.opened.book.Get(file.Number); got.Case.State() != cases.Acknowledged {
		t.Errorf("the case stands %s, want acknowledged", got.Case.State())
	}
	if runs, err := r.opened.executor.Times(file.Number); err != nil || len(runs) != 0 {
		t.Errorf("the executor ran %d plans (%v), want none", len(runs), err)
	}
	if deletes := r.store.deletes(); len(deletes) != 0 {
		t.Errorf("the relay's store deleted by %d filters, want none", len(deletes))
	}
}

// TestAVanishingTheWorkerCantCarryOutYetStopsInWords: on an instance that runs the write policy, a request to vanish
// from a key an open case is about needs the hold store's record of what the case holds, which the worker has no way
// to read yet: the vanishing stops there, in words, with nothing deleted.
func TestAVanishingTheWorkerCantCarryOutYetStopsInWords(t *testing.T) {
	r := openTestWorker(t, withPolicy())
	d, _ := deskOf(t, r, nil)
	signer := nostrtest.NewSigner("vanisher")
	openCase(t, r, report(t, r, "report-about-the-key", cases.Subject{Type: cases.SubjectKey,
		Value: nostrtestKey("vanisher")}), cases.Acknowledged)
	request, err := signer.Sign(t.Context(), nostr.Event{CreatedAt: start.Unix(), Kind: 62,
		Tags: [][]string{{"relay", "ALL_RELAYS"}}})
	if err != nil {
		t.Fatal(err)
	}
	if _, err := d.Vanish(t.Context(), member, request); !errors.Is(err, notReadable) {
		t.Fatalf("Vanish = %v, want %v", err, notReadable)
	}
	if deletes := r.store.deletes(); len(deletes) != 0 {
		t.Errorf("the relay's store deleted by %d filters, want none", len(deletes))
	}
}
