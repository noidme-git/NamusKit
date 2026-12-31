package main

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/executor"
	"github.com/noidme-git/NamusKit/relay/intake"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/sealed"
)

// labelSpace is the label namespace withLabels gives the instance, a made-up one.
const labelSpace = "org.example.moderation"

// withLabels has the instance label its moderators' decisions in public, in labelSpace.
func withLabels() edit {
	return edit{"moderation.json", []string{`"catalogue": "catalogue.json",`,
		`"catalogue": "catalogue.json", "labels": {"namespace": "` + labelSpace + `"},`}}
}

// signed is event signed by signer, dated an hour before the tests' clocks start, plus seconds.
func signed(t *testing.T, signer nostrtest.Signer, event nostr.Event, seconds int) nostr.Event {
	t.Helper()
	event.CreatedAt = start.Add(-time.Hour).Unix() + int64(seconds)
	e, err := signer.Sign(context.Background(), event)
	if err != nil {
		t.Fatal(err)
	}
	return e
}

// bicycle is the seller's listing of a bicycle, as the relay stores it.
func bicycle(t *testing.T) nostr.Event {
	t.Helper()
	return signed(t, nostrtest.NewSigner("seller"), nostr.Event{Kind: 30402,
		Tags: [][]string{{"d", "bicycle"}, {"title", "Bicycle"}}, Content: "A bicycle, barely used"}, 0)
}

// movedTo is who r's case journal records the case numbered n as moved to state by, or "" for no such move.
func movedTo(t *testing.T, r *running, n cases.TicketNumber, state cases.State) casejournal.Actor {
	t.Helper()
	file, err := os.Open(filepath.Join(r.dir, "data", casesFolder, casesFile))
	if err != nil {
		t.Fatal(err)
	}
	defer file.Close()
	lines := bufio.NewScanner(file)
	lines.Buffer(nil, 1<<20)
	for lines.Scan() {
		var l struct {
			Actor casejournal.Actor `json:"actor"`
			Op    string            `json:"op"`
			Case  string            `json:"case"`
			Data  struct {
				To cases.State `json:"to"`
			} `json:"data"`
		}
		if json.Unmarshal(lines.Bytes(), &l) == nil && l.Op == "move" && l.Case == n.String() && l.Data.To == state {
			return l.Actor
		}
	}
	return ""
}

// lastPut is the put of the newest evidence of the case numbered n in r's stores.
func lastPut(t *testing.T, r *running, n cases.TicketNumber) sealed.Entry {
	t.Helper()
	file, _ := r.opened.book.Get(n)
	if len(file.Case.Evidence) == 0 {
		t.Fatal("the case holds no evidence")
	}
	trail, err := r.opened.material.Trail(sealed.Ref(file.Case.Evidence[len(file.Case.Evidence)-1]))
	if err != nil || len(trail) == 0 {
		t.Fatalf("the newest evidence has no trail: %v", err)
	}
	return trail[0]
}

// wrapsTo are the gift wraps among events made for key.
func wrapsTo(events []nostr.Event, key string) int {
	count := 0
	for _, event := range events {
		if event.Kind == giftWrap && slices.Equal(event.TagValues("p"), []string{key}) {
			count++
		}
	}
	return count
}

// TestATakedownRunsOnTheWorkersOwnSteps: a member's takedown of a case about a listing runs to its end on the
// worker's executor, its seal, label and notices on the worker's own steps: the listing is banned and deleted from
// the relay's store, sealed into the case's evidence for the law, its seller traced to the case, labelled removed,
// the seller and the reporter told; and the case is decided, by the member.
func TestATakedownRunsOnTheWorkersOwnSteps(t *testing.T) {
	r := openTestWorker(t, withLabels())
	listing := bicycle(t)
	r.source.Store(listing)
	d, _ := deskOf(t, r, nil)
	file := openCase(t, r, report(t, r, "report-takedown", cases.Subject{Type: cases.SubjectEvent,
		Value: listing.ID}), cases.Acknowledged)
	seller := nostrtestKey("seller")

	if err := d.Takedown(t.Context(), member, file.Number, scamReason, false); err != nil {
		t.Fatalf("Takedown: %v", err)
	}
	decided, _ := r.opened.book.Get(file.Number)
	if decided.Case.State() != cases.Decided || movedTo(t, r, file.Number, cases.Decided) != member {
		t.Errorf("the case stands %s, decided by %q; want decided, by the member", decided.Case.State(),
			movedTo(t, r, file.Number, cases.Decided))
	}
	if put := lastPut(t, r, file.Number); len(decided.Case.Evidence) != 2 || put.Kind != eventsMaterial {
		t.Errorf("the case holds %d pieces of evidence, the newest of kind %q; want the report's and the seal's",
			len(decided.Case.Evidence), put.Kind)
	}
	if !slices.Contains(decided.Traces.Owners, seller) || r.tally.of("evidence.sealed") != 1 {
		t.Errorf("the case traces %v, and %d events were sealed; want the seller traced, and the listing sealed",
			decided.Traces.Owners, r.tally.of("evidence.sealed"))
	}
	published := r.publisher.events()
	labels := slices.DeleteFunc(slices.Clone(published), func(e nostr.Event) bool { return e.Kind != labelKind })
	if len(labels) != 1 || labels[0].PubKey != nostrtestKey(operatorSeed) ||
		!slices.ContainsFunc(labels[0].Tags, func(tag []string) bool {
			return slices.Equal(tag, []string{"l", "removed", labelSpace})
		}) {
		t.Errorf("the labels published are %v, want the operator's one label of the listing, removed", labels)
	}
	if wrapsTo(published, seller) != 1 || wrapsTo(published, nostrtestKey("reporter")) != 1 {
		t.Errorf("%d notices went to the seller and %d to the reporter, want one each", wrapsTo(published, seller),
			wrapsTo(published, nostrtestKey("reporter")))
	}
	deletes := r.store.deletes()
	if !slices.ContainsFunc(deletes, func(f nostr.Filter) bool { return slices.Equal(f.IDs, []string{listing.ID}) }) {
		t.Errorf("the relay's store deleted by %+v, want the listing by its ID among them", deletes)
	}
}

// sealOf is a seal step, for the case numbered n, of what step names.
func sealOf(n cases.TicketNumber, step plans.Step) plans.Step {
	step.Kind, step.Ticket = plans.KindSeal, n.String()
	return step
}

// TestASealRunAgainKeepsNothingMore: a seal step run again, as after a stop before the executor recorded it done,
// keeps nothing more once its parts are the case's newest evidence; a later step, as another plan's, seals again.
func TestASealRunAgainKeepsNothingMore(t *testing.T) {
	r := openTestWorker(t)
	listing := bicycle(t)
	r.source.Store(listing)
	file := openCase(t, r, report(t, r, "report-seal", cases.Subject{Type: cases.SubjectEvent, Value: listing.ID}),
		cases.Acknowledged)
	step, plan := sealOf(file.Number, plans.Step{Events: []string{listing.ID}}), plans.Plan{Ticket: file.Number.String()}
	run := r.opened.steps.runners()[plans.KindSeal]
	evidence := func() int {
		got, _ := r.opened.book.Get(file.Number)
		return len(got.Case.Evidence)
	}
	started := r.clock.Now()
	for range 2 {
		if err := run.Run(t.Context(), plan, step, started); err != nil {
			t.Fatalf("the seal: %v", err)
		}
	}
	if got := evidence(); got != 2 {
		t.Errorf("after the seal ran twice, the case holds %d pieces of evidence, want the report's and one seal's", got)
	}
	r.clock.Advance(time.Minute)
	if err := run.Run(t.Context(), plan, step, r.clock.Now()); err != nil {
		t.Fatalf("the later seal: %v", err)
	}
	if got := evidence(); got != 3 {
		t.Errorf("after a later seal, the case holds %d pieces of evidence, want one more", got)
	}
}

// TestASealKeepsWhatTheRelayHolds: a seal step keeps each event its filters select once, and traces its authors to
// the case but a gift wrap's, whose key is the wrap's alone; one that finds nothing keeps nothing; and one that names
// blobs, which the worker can't read, fails for good.
func TestASealKeepsWhatTheRelayHolds(t *testing.T) {
	r := openTestWorker(t)
	seller := nostrtest.NewSigner("seller")
	note := signed(t, seller, nostr.Event{Kind: 1, Content: "a note"}, 1)
	wrapped := signed(t, nostrtest.NewSigner("a wrap's own key"), nostr.Event{Kind: giftWrap,
		Tags: [][]string{{"p", seller.PublicKey()}}, Content: "sealed"}, 2)
	r.source.Store(bicycle(t), note, wrapped)
	file := openCase(t, r, report(t, r, "report-key", cases.Subject{Type: cases.SubjectKey,
		Value: seller.PublicKey()}), cases.Acknowledged)
	nothing := openCase(t, r, report(t, r, "report-gone", anEvent()), cases.Acknowledged)
	plan := plans.Plan{Ticket: file.Number.String()}
	run := r.opened.steps.runners()[plans.KindSeal]

	step := sealOf(file.Number, plans.Step{Keys: []string{seller.PublicKey()}, WrapsTo: []string{seller.PublicKey()},
		Events: []string{note.ID}})
	if err := run.Run(t.Context(), plan, step, r.clock.Now()); err != nil {
		t.Fatalf("the seal: %v", err)
	}
	got, _ := r.opened.book.Get(file.Number)
	if r.tally.of("evidence.sealed") != 3 || !slices.Equal(got.Traces.Owners, []string{seller.PublicKey()}) {
		t.Errorf("%d events were sealed, and the case traces %v; want the listing, the note and the wrap, each once, "+
			"and the seller alone", r.tally.of("evidence.sealed"), got.Traces.Owners)
	}
	before, _ := r.opened.book.Get(nothing.Number)
	if err := run.Run(t.Context(), plans.Plan{Ticket: nothing.Number.String()},
		sealOf(nothing.Number, plans.Step{Events: []string{anEvent().Value}}), r.clock.Now()); err != nil {
		t.Fatalf("a seal of what the relay doesn't hold: %v", err)
	}
	if after, _ := r.opened.book.Get(nothing.Number); len(after.Case.Evidence) != len(before.Case.Evidence) {
		t.Errorf("a seal of nothing added %d pieces of evidence, want none",
			len(after.Case.Evidence)-len(before.Case.Evidence))
	}
	blobs := sealOf(file.Number, plans.Step{Blobs: []string{photoA}})
	if err := run.Run(t.Context(), plan, blobs, r.clock.Now()); !errors.Is(err, executor.ErrFinal) {
		t.Errorf("a seal of blobs = %v, want a failure for good", err)
	}
}

// TestTheReportersUpdateGoesToTheirReportsKey: the notify-reporter step tells the key the report came from, as its
// sealed reporter material keeps it; a reporter who left a contact alone, a case with no reporter, and one whose
// material is shredded, have no one it tells.
func TestTheReportersUpdateGoesToTheirReportsKey(t *testing.T) {
	r := openTestWorker(t)
	run := r.opened.steps.runners()[plans.KindNotifyReporter]
	step := plans.Step{Kind: plans.KindNotifyReporter, Outcome: plans.OutcomeRemoved}
	withKey := openCase(t, r, report(t, r, "report-key", anEvent()), cases.Acknowledged)
	contact, err := r.opened.material.Put(intake.ReporterMaterial, []byte(`{"contact":"a phone number"}`))
	if err != nil {
		t.Fatal(err)
	}
	contactOnly := report(t, r, "report-contact", anEvent())
	contactOnly.Reporter = cases.SealedRef(contact)
	unknown := report(t, r, "report-unknown", anEvent())
	unknown.Reporter = ""
	for _, c := range []casejournal.CaseFile{withKey, openCase(t, r, contactOnly, cases.Acknowledged),
		openCase(t, r, unknown, cases.Acknowledged)} {
		if err := run.Run(t.Context(), plans.Plan{Ticket: c.Number.String(), Why: scamReason}, step,
			r.clock.Now()); err != nil {
			t.Fatalf("the update of %s: %v", c.Case.ID, err)
		}
	}
	if got := r.publisher.events(); len(got) != 1 || wrapsTo(got, nostrtestKey("reporter")) != 1 {
		t.Errorf("%d updates went out, %d to the reporter's key; want one, to the key", len(got),
			wrapsTo(got, nostrtestKey("reporter")))
	}
}

// failing is a publisher that refuses or fails every event, as err says.
type failing struct {
	err error
}

// Publish returns f's error.
func (f failing) Publish(context.Context, nostr.Event) error {
	return f.err
}

// TestAStepsEventTheRelayRefusesFailsForGood: a label, a notice or a deletion the relay refuses fails its step for
// good, as publishing it again can't mend it; a relay that can't be reached fails it for now, to try again.
func TestAStepsEventTheRelayRefusesFailsForGood(t *testing.T) {
	r := openTestWorker(t, withLabels())
	file := openCase(t, r, report(t, r, "report-refused", anEvent()), cases.Acknowledged)
	plan := plans.Plan{Ticket: file.Number.String(), Why: scamReason}
	label := plans.Step{Kind: plans.KindLabel, Label: plans.LabelRemoved, Namespace: labelSpace,
		Events: []string{anEvent().Value}}
	tests := []struct {
		name  string
		err   error
		final bool
	}{
		{"refused", refused("blocked"), true},
		{"unreachable", errors.New("the relay's socket refused the connection"), false},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			work := r.opened.steps
			work.publisher = failing{tc.err}
			for kind, step := range map[plans.Kind]plans.Step{plans.KindLabel: label,
				plans.KindNotifyReporter: {Kind: plans.KindNotifyReporter, Outcome: plans.OutcomeRemoved}} {
				err := work.runners()[kind].Run(t.Context(), plan, step, r.clock.Now())
				if err == nil || errors.Is(err, executor.ErrFinal) != tc.final {
					t.Errorf("the %s step = %v, failed for good: %v; want %v", kind, err,
						errors.Is(err, executor.ErrFinal), tc.final)
				}
			}
		})
	}
}

// TestAnUnlabelWithdrawsTheLabelsTheRelayHolds: the label step publishes the operator's label, dated when the step
// started, and the unlabel step the deletion of those the relay holds of the same word on what it names; once the
// relay holds none, the unlabel step is done, publishing nothing.
func TestAnUnlabelWithdrawsTheLabelsTheRelayHolds(t *testing.T) {
	r := openTestWorker(t, withLabels())
	file := openCase(t, r, report(t, r, "report-held", anEvent()), cases.Acknowledged)
	plan, started := plans.Plan{Ticket: file.Number.String()}, start.Add(-time.Minute)
	held := plans.Step{Kind: plans.KindLabel, Label: plans.LabelHeld, Namespace: labelSpace,
		Events: []string{anEvent().Value}}
	if err := r.opened.steps.runners()[plans.KindLabel].Run(t.Context(), plan, held, started); err != nil {
		t.Fatalf("the label: %v", err)
	}
	published := r.publisher.events()
	if len(published) != 1 || published[0].Kind != labelKind || published[0].CreatedAt != started.Unix() {
		t.Fatalf("the label step published %v, want one label dated when it started", published)
	}
	label := published[0]
	r.source.Store(label)
	withdraw := held
	withdraw.Kind = plans.KindUnlabel
	unlabel := r.opened.steps.runners()[plans.KindUnlabel]
	if err := unlabel.Run(t.Context(), plan, withdraw, r.clock.Now()); err != nil {
		t.Fatalf("the unlabel: %v", err)
	}
	published = r.publisher.events()
	if len(published) != 2 || published[1].Kind != 5 ||
		!slices.Equal(published[1].TagValues("e"), []string{label.ID}) {
		t.Fatalf("the unlabel step published %v, want the label's deletion", published[1:])
	}
	r.source.Remove(label.ID)
	if err := unlabel.Run(t.Context(), plan, withdraw, r.clock.Now()); err != nil || len(r.publisher.events()) != 2 {
		t.Errorf("an unlabel once the relay holds no label = %v, published %d more; want done, with none", err,
			len(r.publisher.events())-2)
	}
}
