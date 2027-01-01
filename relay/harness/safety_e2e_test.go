package harness_test

import (
	"bytes"
	"context"
	"crypto/ed25519"
	"crypto/sha256"
	"crypto/x509"
	"encoding/hex"
	"encoding/json"
	"encoding/pem"
	"errors"
	"fmt"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"testing"
	"testing/fstest"
	"time"

	"github.com/noidme-git/NamusKit/relay/banfile"
	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/blobstore"
	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/contract/contracttest"
	"github.com/noidme-git/NamusKit/relay/executor"
	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/follow/followtest"
	"github.com/noidme-git/NamusKit/relay/harness"
	"github.com/noidme-git/NamusKit/relay/holds"
	"github.com/noidme-git/NamusKit/relay/intake"
	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/keyfile"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/notices"
	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/facts"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
	"github.com/noidme-git/NamusKit/relay/policy/rules"
	"github.com/noidme-git/NamusKit/relay/relaylink"
	"github.com/noidme-git/NamusKit/relay/reload"
	"github.com/noidme-git/NamusKit/relay/rights"
	"github.com/noidme-git/NamusKit/relay/sealed"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/wrap"
)

// The safety flows, end to end: a report that becomes a case, an acknowledgement and a decision; a request to vanish;
// and a listing held once enough people report it. Each flow is one function, which goes through a relay as the
// people's apps and the operator's services do, and through the real modules behind it: the write policy's rules, the
// ban list's file, intake, the case journal, the sealed store, the notices, the hold rules, the executor and the
// data-rights requests. It runs twice: here on followtest's relay, in the test's process, with the write policy's
// chain deciding what it takes, on a clock the test moves; and, behind the harness tag, on strfry, which runs
// relay-policy as its plugin (safety_strfry_test.go).

// safetyProfile is the write policy of the flows' relay: notes, requests to vanish, gift wraps and listings, but none
// the ban list bans, each refusal naming its rule.
const safetyProfile = `{"v":1,"reasons":{"ruleRefs":true},"rules":[
	{"rule":"kinds","options":{"accept":[1,62,1059,30402]}},{"rule":"bans","options":{}}]}`

// The kinds the flows' events are of.
const (
	noteKind    nostr.Kind = 1
	vanishKind  nostr.Kind = 62
	wrapKind    nostr.Kind = 1059
	listingKind nostr.Kind = 30402
)

// safetyRelay is the relay a flow runs on.
type safetyRelay struct {
	// publish sends the relay an event as a client does, and gives its answer.
	publish func(t testing.TB, event nostr.Event) nostr.RelayMessage
	// read asks the relay for its stored events as a client does.
	read func(t testing.TB, filters ...nostr.Filter) harness.Answer
	// link is how the operator's services read the relay.
	link relaylink.Link
	// store is the relay's own store, as the executor changes it.
	store executor.Relay
	// banList is the path of the ban list the relay's write policy reads.
	banList string
	// facts are the facts the operator's services read, and the hold store they keep held events in.
	facts *facts.Store
	clock follow.Clock
	// pass lets time pass on clock.
	pass func(d time.Duration)
}

// fakeSafetyRelay is followtest's relay behind the write policy's chain, built from safetyProfile as relay-policy
// builds it, on a clock the test moves. Its facts are its write policy's own.
func fakeSafetyRelay(t *testing.T) safetyRelay {
	t.Helper()
	source, clock := followtest.NewSource(), testkit.NewManualClock(time.Date(2027, 1, 15, 9, 30, 0, 0, time.UTC))
	dir := testkit.TempDir(t, map[string]string{"bans.jsonl": ""})
	banList := filepath.Join(dir, "bans.jsonl")
	loaded := succeeded(profile.Load(fstest.MapFS{"policy.json": {Data: []byte(safetyProfile)}}, "policy.json"))(t)
	chain := succeeded(profile.Build(loaded, profile.Deps{Rules: rules.Registry(nil, nil)}))(t)
	kept := openFacts(t, banList, clock)
	return safetyRelay{
		publish: func(t testing.TB, event nostr.Event) nostr.RelayMessage {
			t.Helper()
			in := policy.Input{Event: event, Raw: nostrtest.JSON(event), Received: clock.Now(), Now: clock.Now(),
				Source: policy.Source{Type: policy.SourceIPv6, Network: "network"}}
			decision := chain.Decide(in, kept)
			if failed := chain.Commit(in, decision, kept); len(failed) > 0 {
				t.Fatalf("the write policy's rules %q failed", failed)
			}
			taken := decision.Action == policy.Accept
			if taken {
				source.Publish(event)
			}
			return nostr.RelayMessage{Type: nostr.MessageOK, EventID: event.ID, Accepted: taken,
				Text: decision.String()}
		},
		read: func(t testing.TB, filters ...nostr.Filter) harness.Answer {
			t.Helper()
			return harness.Answer{Events: storedOn(t, source, filters...)}
		},
		link: relaylink.Link{Live: source}, store: fakeStrfry{source}, banList: banList, facts: kept, clock: clock,
		pass: clock.Advance,
	}
}

// openFacts opens a store of facts of the test's own, which reads the ban list at banList.
func openFacts(t *testing.T, banList string, clock follow.Clock) *facts.Store {
	t.Helper()
	reader := succeeded(banfile.OpenReader(banList, reload.Options{Now: clock.Now}))(t)
	store := succeeded(facts.Open(facts.Options{Dir: t.TempDir(), Now: clock.Now, Bans: reader}))(t)
	closing(t, store.Close)
	return store
}

// storedOn is the events source stores that filters match, as a stored read gives them.
func storedOn(t testing.TB, source follow.Source, filters ...nostr.Filter) []nostr.Event {
	t.Helper()
	var stored []nostr.Event
	for _, filter := range filters {
		read, err := source.Events(context.Background(), filter, false)
		if err != nil {
			t.Fatal(err)
		}
		for event, err := range read {
			if err != nil {
				t.Fatal(err)
			}
			stored = append(stored, event)
		}
	}
	return stored
}

// fakeStrfry is followtest's relay as strfry's own commands change its store (executor.Relay).
type fakeStrfry struct {
	source *followtest.Source
}

// Delete takes every event filter matches off the relay, telling no reader.
func (f fakeStrfry) Delete(ctx context.Context, filter nostr.Filter) error {
	read, err := f.source.Events(ctx, filter, false)
	if err != nil {
		return err
	}
	for event, err := range read {
		if err != nil {
			return err
		}
		f.source.Remove(event.ID)
	}
	return nil
}

// Import puts the event raw holds on the relay, past its write policy.
func (f fakeStrfry) Import(_ context.Context, raw []byte) error {
	event, err := nostr.ParseEvent(raw)
	if err == nil {
		f.source.Store(event)
	}
	return err
}

// succeeded gives value to a test, or fails it with err.
func succeeded[T any](value T, err error) func(t testing.TB) T {
	return func(t testing.TB) T {
		t.Helper()
		if err != nil {
			t.Fatal(err)
		}
		return value
	}
}

// closing closes what the test opened as it ends, failing it when that fails.
func closing(t *testing.T, closeIt func() error) {
	t.Cleanup(func() {
		if err := closeIt(); err != nil {
			t.Errorf("closing: %v", err)
		}
	})
}

// The operator's catalogue, and the clock its one class runs on.
const (
	safetyCatalogue = `{"v":1,"version":1,"issuedDate":1800000000,"languages":["en"],
		"reasons":[{"id":"scam","title":{"en":"Scam or fraud"},"subjects":["item"],"clockID":"standard"}],
		"clocks":[{"id":"standard","acknowledgeWithin":86400,"resolveWithin":1296000}]}`
	resolveWithin = 15 * 24 * time.Hour
)

// Who the operator's desk acts as in its stores: a module, and a member of staff.
const (
	deskActor  = "system:desk"
	staffActor = "staff:7f3a"
)

// eventsKind is the kind of material a takedown's evidence is sealed as.
const eventsKind = "events"

// safetyDesk is the operator's side of a flow: the stores and services of a moderation worker, on the relay, with
// each step the worker takes for a report in the order package intake gives.
type safetyDesk struct {
	t        testing.TB
	relay    safetyRelay
	instance plans.Instance
	book     *casejournal.Store
	material *sealed.Store
	intake   *intake.Intake
	notices  *notices.Notices
	executor *executor.Executor
	operator *contracttest.Mailbox
	reports  *contracttest.Mailbox // the report key's
	bans     *banfile.Reader
}

// newSafetyDesk opens a desk on relay, in folders of the test's, for an instance that runs modules beside its relay,
// with the hold rules given and, for a vanishing, what ends a key's ownership of its blobs.
func newSafetyDesk(t *testing.T, relay safetyRelay, rules holds.Rules, owners executor.BlobOwners,
	modules ...plans.Module) *safetyDesk {
	t.Helper()
	now := relay.clock.Now
	d := &safetyDesk{t: t, relay: relay, instance: plans.Instance{Modules: modules},
		operator: contracttest.NewMailbox("operator", nil, now, wrap.Options{}),
		reports:  contracttest.NewMailbox("report key", nil, now, wrap.Options{}),
		bans:     succeeded(banfile.OpenReader(relay.banList, reload.Options{Now: now}))(t)}

	der := succeeded(x509.MarshalPKCS8PrivateKey(ed25519.NewKeyFromSeed(digestOf("audit"))))(t)
	keys := testkit.TempDir(t, map[string]string{
		"audit":    string(pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: der})),
		"master":   hex.EncodeToString(digestOf("master")) + "\n",
		"evidence": hex.EncodeToString(digestOf("evidence")) + "\n",
	})
	key := func(name string) keyfile.Key {
		return succeeded(keyfile.LoadFile(filepath.Join(keys, name)))(t)
	}
	table := succeeded(rights.Clocks(cases.Table{"standard": {AcknowledgeWithin: 24 * time.Hour,
		ResolveWithin: resolveWithin}}))(t)
	d.book = succeeded(casejournal.Open(casejournal.Options{Dir: t.TempDir(), Name: "cases.journal", Now: now,
		Table: table, AuditKey: key("audit")}))(t)
	closing(t, d.book.Close)
	const month = 30 * 24 * time.Hour
	d.material = succeeded(sealed.Open(sealed.Options{Dir: t.TempDir(), Now: now, MasterKey: key("master"),
		EvidenceKey: key("evidence"), Kinds: []sealed.Kind{
			{Name: intake.ReportMaterial, Class: sealed.Online, Retention: month},
			{Name: intake.ReporterMaterial, Class: sealed.Online, Retention: month},
			{Name: rights.RegistrationRecord, Class: sealed.Offline, Retention: month},
			{Name: eventsKind, Class: sealed.Offline, Retention: month}}}))(t)
	closing(t, d.material.Close)

	catalogue := succeeded(intake.ParseCatalogue([]byte(safetyCatalogue), intake.CatalogueOptions{}))(t)
	d.intake = succeeded(intake.New(intake.Options{Mailbox: d.reports,
		Catalogue: func() intake.Catalogue { return catalogue }, Cases: deskCases{d.book},
		Material: deskMaterial{d.material}, Now: now, Limits: intake.DefaultLimits(), Random: testkit.Random("intake"),
		HoldRules: func() holds.Rules { return rules }, Records: deskRecords{relay.facts}}))(t)
	templates := fstest.MapFS{}
	for _, name := range []string{"author-removed", "author-held", "author-approved", "reporter-acknowledged",
		"reporter-removed", "reporter-held", "reporter-approved"} {
		templates["en/"+name+".tmpl"] = &fstest.MapFile{Data: []byte(name + " {{.Ticket}}")}
	}
	d.notices = succeeded(notices.New(d.operator, notices.Options{Templates: templates, Fallback: []string{"en"},
		Titles: notices.Titles{"scam": {"en": "Scam or fraud"}}}))(t)
	d.executor = succeeded(executor.Open(executor.Options{Dir: t.TempDir(), Name: "plans.journal", Now: now,
		After: relay.clock.After, Targets: executor.Targets{Relay: relay.store, Reader: deskReader{relay.link},
			Holds: deskHolds{relay.facts, now}, Bans: banfile.NewWriter(relay.banList, nil), Owners: owners,
			Cases: d.book, Runners: map[plans.Kind]executor.Runner{plans.KindSeal: deskRunner(d.seal),
				plans.KindNotifyAuthor:   deskRunner(d.notifyAuthor),
				plans.KindNotifyReporter: deskRunner(d.notifyReporter)}}}))(t)
	closing(t, d.executor.Close)
	return d
}

// digestOf is the SHA-256 of seed: 32 bytes a test takes for a key.
func digestOf(seed string) []byte {
	sum := sha256.Sum256([]byte(seed))
	return sum[:]
}

// follow follows the events filter matches on the relay as the operator's services do, until the test ends, and
// gives each on the channel it returns.
func (d *safetyDesk) follow(t *testing.T, filter nostr.Filter) <-chan nostr.Event {
	t.Helper()
	follower := succeeded(d.relay.link.Follower(filter, follow.Options{Clock: d.relay.clock}))(t)
	followed, done := make(chan nostr.Event), make(chan struct{})
	ctx, cancel := context.WithCancel(context.Background())
	go func() {
		defer close(done)
		_ = follower.Run(ctx, func(event nostr.Event) error {
			select {
			case followed <- event:
				return nil
			case <-ctx.Done():
				return ctx.Err()
			}
		})
	}()
	t.Cleanup(func() {
		cancel()
		<-done
	})
	return followed
}

// nextOf is the next event followed gives, failing the test when none comes within a while.
func nextOf(t *testing.T, followed <-chan nostr.Event) nostr.Event {
	t.Helper()
	select {
	case event := <-followed:
		return event
	case <-time.After(30 * time.Second):
		t.Fatal("no event came from the relay")
		return nostr.Event{}
	}
}

// take takes report, a gift wrap the report key's follower gave, into its case, and does what intake says comes next,
// in its order: it answers the reporter, acknowledges the case, holds its subject when a rule says so, and deletes the
// wrap from the relay. attested is the key its connection logged in as, from an attested device, as the relay's gate
// knows; "" for none.
func (d *safetyDesk) take(t *testing.T, report nostr.Event, attested string) intake.Result {
	t.Helper()
	ctx := context.Background()
	result := succeeded(d.intake.Wrap(ctx, report, intake.Origin{AttestedKey: attested}))(t)
	if update := result.Update; update.State == cases.TicketAcknowledged {
		answer := succeeded(d.notices.ReporterUpdate(ctx, notices.Notice{Case: result.Case, To: update.To,
			Digest: update.Digest, At: result.Case.Trail[0].At}))(t)
		publishTaken(t, d.relay, answer)
		result.Case = succeeded(d.book.Apply(result.Number, casejournal.Move(cases.Acknowledged), deskActor))(t).Case
	}
	if result.Hold.Name != "" {
		var live []string
		address := succeeded(nostr.ParseAddress(result.Case.Subject.Value))(t)
		for _, event := range storedOn(t, d.relay.link.StoredEvents(), filterOf(address)) {
			live = append(live, event.ID)
		}
		hold := succeeded(result.Hold.Hold(result.Case, live, nil, d.instance))(t)
		if err := d.executor.Run(ctx, hold.Plan); err != nil {
			t.Fatalf("the hold: %v", err)
		}
	}
	for _, id := range result.Delete.Events {
		if err := d.relay.store.Delete(ctx, nostr.Filter{IDs: []string{id}}); err != nil {
			t.Fatalf("deleting the report's wrap: %v", err)
		}
	}
	return result
}

// stateOf is where the case numbered n stands.
func (d *safetyDesk) stateOf(t *testing.T, n cases.TicketNumber) cases.State {
	t.Helper()
	file, found := d.book.Get(n)
	if !found {
		t.Fatal("the case journal holds no such case")
	}
	return file.Case.State()
}

// deskRunner is a function that runs the steps of one kind (executor.Runner).
type deskRunner func(ctx context.Context, plan plans.Plan, step plans.Step, started time.Time) error

// Run calls r.
func (r deskRunner) Run(ctx context.Context, plan plans.Plan, step plans.Step, started time.Time) error {
	return r(ctx, plan, step, started)
}

// seal keeps the events step names, as the relay stores them, sealed, as its case's evidence.
func (d *safetyDesk) seal(ctx context.Context, _ plans.Plan, step plans.Step, _ time.Time) error {
	filters, err := step.Filters()
	if err != nil {
		return err
	}
	var lines bytes.Buffer
	for _, filter := range filters {
		read, err := d.relay.link.StoredEvents().Events(ctx, filter, false)
		if err != nil {
			return err
		}
		for event, err := range read {
			if err != nil {
				return err
			}
			lines.Write(append(nostrtest.JSON(event), '\n'))
		}
	}
	number, err := cases.ParseTicketNumber(step.Ticket)
	if err != nil {
		return err
	}
	ref, err := d.material.Put(eventsKind, lines.Bytes())
	if err == nil {
		_, err = d.book.Apply(number, casejournal.Evidence(cases.SealedRef(ref)), deskActor)
	}
	return err
}

// send publishes event to the relay, which takes it.
func (d *safetyDesk) send(event nostr.Event) error {
	if answer := d.relay.publish(d.t, event); !answer.Accepted {
		return fmt.Errorf("%w: the relay refused a notice: %s", executor.ErrFinal, answer.Text)
	}
	return nil
}

// notifyAuthor tells each key step names the outcome of the plan's case.
func (d *safetyDesk) notifyAuthor(ctx context.Context, plan plans.Plan, step plans.Step, started time.Time) error {
	file, err := d.fileOf(plan)
	if err != nil {
		return err
	}
	for _, key := range step.Keys {
		notice, err := d.notices.AuthorNotice(ctx, notices.Notice{Case: file.Case, Outcome: step.Outcome,
			Why: plan.Why, To: key, At: started})
		if err != nil {
			return err
		}
		if err := d.send(notice); err != nil {
			return err
		}
	}
	return nil
}

// notifyReporter tells the reporter of the plan's case its outcome, at the key its sealed material keeps.
func (d *safetyDesk) notifyReporter(ctx context.Context, plan plans.Plan, step plans.Step, started time.Time) error {
	file, err := d.fileOf(plan)
	if err != nil {
		return err
	}
	raw, err := deskMaterial{d.material}.Read(ctx, file.Case.Reporter, file.Number)
	if err != nil {
		return err
	}
	reporter, err := intake.ParseReporter(raw)
	if err != nil {
		return err
	}
	update, err := d.notices.ReporterUpdate(ctx, notices.Notice{Case: file.Case, Outcome: step.Outcome, Why: plan.Why,
		To: reporter.Key, At: started})
	if err != nil {
		return err
	}
	return d.send(update)
}

// fileOf is the case plan is of, as the case journal holds it.
func (d *safetyDesk) fileOf(plan plans.Plan) (casejournal.CaseFile, error) {
	number, err := cases.ParseTicketNumber(plan.Ticket)
	if err != nil {
		return casejournal.CaseFile{}, err
	}
	file, found := d.book.Get(number)
	if !found {
		return casejournal.CaseFile{}, casejournal.ErrNoCase
	}
	return file, nil
}

// deskCases is the operator's case journal as intake and the data-rights requests open cases in it and find them
// (intake.Cases, rights.Cases).
type deskCases struct {
	book *casejournal.Store
}

// Open opens c in the journal.
func (c deskCases) Open(_ context.Context, opened cases.Case) (cases.Case, error) {
	file, err := c.book.OpenCase(opened, deskActor)
	return file.Case, err
}

// Find is the case numbered n, and whether there is one.
func (c deskCases) Find(_ context.Context, n cases.TicketNumber) (cases.Case, bool, error) {
	file, found := c.book.Get(n)
	return file.Case, found, nil
}

// Move moves the case numbered n to the state to.
func (c deskCases) Move(_ context.Context, n cases.TicketNumber, to cases.State) (cases.Case, error) {
	file, err := c.book.Apply(n, casejournal.Move(to), deskActor)
	return file.Case, err
}

// About is every case the journal traces to key.
func (c deskCases) About(_ context.Context, key string) ([]cases.Case, error) {
	var about []cases.Case
	for _, file := range c.book.Query(casejournal.Query{Owner: key}) {
		about = append(about, file.Case)
	}
	return about, nil
}

// deskMaterial is the operator's sealed store as intake keeps a case's material in it (intake.Material).
type deskMaterial struct {
	store *sealed.Store
}

// Keep seals data as material of kind.
func (m deskMaterial) Keep(_ context.Context, kind string, data []byte) (cases.SealedRef, error) {
	ref, err := m.store.Put(kind, data)
	return cases.SealedRef(ref), err
}

// Read opens the material ref references, for the case numbered n.
func (m deskMaterial) Read(_ context.Context, ref cases.SealedRef, n cases.TicketNumber) ([]byte, error) {
	return m.store.Get(sealed.Ref(ref), deskActor, "case:"+n.String())
}

// deskRecords is what the operator knows of reporters and subjects (intake.Records): when its relay first saw a key,
// by its facts. No key has standing, and no subject a place.
type deskRecords struct {
	facts *facts.Store
}

// FirstSeen is when the relay first took an event by key.
func (r deskRecords) FirstSeen(_ context.Context, key string) (time.Time, error) {
	at, _ := r.facts.FirstSeen(key)
	return at, nil
}

// HasStanding gives none.
func (deskRecords) HasStanding(context.Context, string) (bool, error) { return false, nil }

// Areas gives none.
func (deskRecords) Areas(context.Context, cases.Subject) ([]string, error) { return nil, nil }

// deskReader reads the relay's own store for the executor (executor.Reader).
type deskReader struct {
	link relaylink.Link
}

// Read gives the events of ids the relay stores, each as its JSON.
func (r deskReader) Read(ctx context.Context, ids []string) (map[string][]byte, error) {
	read, err := r.link.StoredEvents().Events(ctx, nostr.Filter{IDs: ids}, false)
	if err != nil {
		return nil, err
	}
	found := map[string][]byte{}
	for event, err := range read {
		if err != nil {
			return nil, err
		}
		found[event.ID] = nostrtest.JSON(event)
	}
	return found, nil
}

// deskHolds is the write policy's hold store as the executor changes it (executor.HoldStore).
type deskHolds struct {
	facts *facts.Store
	now   func() time.Time
}

// Hold keeps the event raw holds for review, for why.
func (h deskHolds) Hold(_ context.Context, id string, raw []byte, why string) error {
	event, err := nostr.ParseEvent(raw)
	if err != nil {
		return err
	}
	h.facts.Hold(policy.Input{Event: event, Raw: raw, Received: h.now(), Now: h.now(),
		Source: policy.Source{Type: policy.SourceImport}}, []nostr.Reason{policy.HoldFor(why).Reason})
	if _, isHeld := h.facts.Held(id); !isHeld {
		return fmt.Errorf("%w: the hold store kept nothing", executor.ErrFinal)
	}
	return nil
}

// Approve approves the event held by id, and gives its JSON.
func (h deskHolds) Approve(_ context.Context, id string) ([]byte, error) {
	held, err := h.facts.Approve(id)
	return held.Raw, err
}

// Release drops the event held by id.
func (h deskHolds) Release(_ context.Context, id string) error {
	_, err := h.facts.Reject(id)
	if errors.Is(err, facts.ErrNotHeld) {
		return nil
	}
	return err
}

// signedBy is event signed by signer.
func signedBy(t testing.TB, signer nostrtest.Signer, event nostr.Event) nostr.Event {
	t.Helper()
	return succeeded(signer.Sign(context.Background(), event))(t)
}

// publishTaken sends relay event, which it takes.
func publishTaken(t testing.TB, relay safetyRelay, event nostr.Event) {
	t.Helper()
	if answer := relay.publish(t, event); !answer.Accepted {
		t.Fatalf("the relay refused an event of kind %d: %q", event.Kind, answer.Text)
	}
}

// publishRefused sends relay event, which it refuses by the rule given.
func publishRefused(t testing.TB, relay safetyRelay, event nostr.Event, rule string) {
	t.Helper()
	if answer := relay.publish(t, event); answer.Accepted || !strings.HasSuffix(answer.Text, "["+rule+"]") {
		t.Errorf("sent again, the relay answered %t, %q; want it refused by %s", answer.Accepted, answer.Text, rule)
	}
}

// checkServed checks which of events relay serves: each, or none.
func checkServed(t testing.TB, relay safetyRelay, what string, want bool, events ...nostr.Event) {
	t.Helper()
	for _, event := range events {
		answer := relay.read(t, nostr.Filter{IDs: []string{event.ID}})
		if answer.Refusal != "" {
			t.Fatalf("the relay refused a read: %q", answer.Refusal)
		}
		if served := len(answer.Events) == 1; served != want {
			t.Errorf("%s: an event of kind %d is served: %t, want %t", what, event.Kind, served, want)
		}
	}
}

// filterOf is the filter of what a relay stores at address.
func filterOf(address nostr.Address) nostr.Filter {
	return nostr.Filter{Kinds: []nostr.Kind{address.Kind}, Authors: []string{address.PubKey},
		Tags: map[string][]string{"d": {address.Identifier}}}
}

// wrapsTo is the filter of the gift wraps made for key.
func wrapsTo(key string) nostr.Filter {
	return nostr.Filter{Kinds: []nostr.Kind{wrapKind}, Tags: map[string][]string{"p": {key}}}
}

// bicycle is a listing seller publishes now.
func bicycle(t testing.TB, relay safetyRelay, seller nostrtest.Signer) nostr.Event {
	t.Helper()
	return signedBy(t, seller, nostr.Event{CreatedAt: relay.clock.Now().Unix(), Kind: listingKind,
		Tags: [][]string{{"d", "bicycle"}, {"title", "A bicycle"}}, Content: "Ridden twice"})
}

// reportText is what a report says.
const reportText = "Asked me to pay outside the app"

// reportOf is a report, under id, of listing for scam, as a reporter's app writes it before it wraps it.
func reportOf(listing nostr.Event, id string, at time.Time) nostr.Event {
	address, _ := listing.Address()
	return nostr.Event{CreatedAt: at.Unix(), Kind: intake.KindReport, Tags: [][]string{
		{"a", address.String(), "spam"}, {"p", listing.PubKey}, {"reason", "scam"}, {"report", id}},
		Content: reportText}
}

// messagesTo are the private messages the relay serves mailbox's holder that are from the operator, as their app
// opens them: by the state of the ticket each tells of, "" for one that tells of none.
func messagesTo(t testing.TB, relay safetyRelay, mailbox *contracttest.Mailbox,
	operator string) map[string]nostr.Event {
	t.Helper()
	messages := map[string]nostr.Event{}
	for _, event := range relay.read(t, wrapsTo(mailbox.PublicKey())).Events {
		opened := succeeded(mailbox.Unwrap(context.Background(), event))(t)
		if opened.Seal.PubKey != operator || opened.Rumor.PubKey != operator {
			t.Error("a message isn't from the operator's key")
		}
		messages[strings.Join(opened.Rumor.TagValues("state"), ",")] = opened.Rumor
	}
	return messages
}

// checkTag checks that message has the one value want by the tag name.
func checkTag(t testing.TB, message nostr.Event, name, want string) {
	t.Helper()
	if got := message.TagValues(name); !slices.Equal(got, []string{want}) {
		t.Errorf("the message's %q tag gives %q, want %q", name, got, want)
	}
}

// reportFlow: a person reports a listing in a gift wrap to the report key. The report opens a case whose number their
// app works out from the report's ID alone; the acknowledgement comes back to them, from the operator's key, with
// that number, when it's due, and the digest of the report as their app recorded it; and the relay keeps no copy of
// the report. Staff then take the listing down: it's gone, a copy sent again is refused, its seller is told, and the
// reporter hears the decision under the same number.
func reportFlow(t *testing.T, relay safetyRelay) {
	// The report's ID and the number it gives, a vector of the kits' (relay-vectors/tickets.json).
	const reportID, ticket = "3F2504E0-4F89-11D3-9A0C-0305E82C3301", "R-9KHF-TR9Q-GHM3"
	desk := newSafetyDesk(t, relay, nil, nil)
	reports := desk.follow(t, wrapsTo(desk.reports.PublicKey()))
	now := relay.clock.Now
	seller, reporter := nostrtest.NewSigner("seller"), contracttest.NewMailbox("reporter", nil, now, wrap.Options{})
	listing := bicycle(t, relay, seller)
	publishTaken(t, relay, listing)

	reported := now()
	report := succeeded(reporter.Wrap(t.Context(), reportOf(listing, reportID, reported), desk.reports.PublicKey()))(t)
	publishTaken(t, relay, report)
	result := desk.take(t, nextOf(t, reports), "")

	if result.Outcome != intake.Opened || result.Number.String() != ticket {
		t.Fatalf("the report %s the case %s, want the case %s opened", result.Outcome, result.Number, ticket)
	}
	if state := desk.stateOf(t, result.Number); state != cases.Acknowledged {
		t.Errorf("the case stands %s, want acknowledged", state)
	}
	checkServed(t, relay, "the report, once taken", false, report)
	messages := messagesTo(t, relay, reporter, desk.operator.PublicKey())
	acknowledged, found := messages["acknowledged"]
	if !found || len(messages) != 1 {
		t.Fatalf("the reporter has %d messages, want the acknowledgement alone", len(messages))
	}
	checkTag(t, acknowledged, "ticket", ticket)
	checkTag(t, acknowledged, "due", strconv.FormatInt(result.Case.Trail[0].At.Add(resolveWithin).Unix(), 10))
	checkTag(t, acknowledged, "digest", hex.EncodeToString(digestOf(fmt.Sprintf(
		`{"answers":{"links":[]},"creationDate":%d,"details":"%s","evidenceCount":0,"id":"%s",`+
			`"reasonID":"scam","subjectKind":"item","v":1}`, reported.Unix(), reportText, reportID))))

	plan := succeeded(plans.Takedown{Case: result.Case}.Plan(desk.instance))(t)
	if err := desk.executor.RunBy(t.Context(), plan, staffActor); err != nil {
		t.Fatalf("the takedown: %v", err)
	}
	if state := desk.stateOf(t, result.Number); state != cases.Decided {
		t.Errorf("the case stands %s, want decided", state)
	}
	checkServed(t, relay, "the listing taken down", false, listing)
	relay.pass(banListRead)
	publishRefused(t, relay, listing, "bans.address")
	decided, found := messagesTo(t, relay, reporter, desk.operator.PublicKey())["decided"]
	if !found {
		t.Fatal("the reporter wasn't told the decision")
	}
	checkTag(t, decided, "ticket", ticket)
	checkTag(t, decided, "outcome", "removed")
	told := messagesTo(t, relay, contracttest.NewMailbox("seller", nil, now, wrap.Options{}), desk.operator.PublicKey())
	if len(told) != 1 {
		t.Errorf("the seller has %d messages, want the decision alone", len(told))
	}
}

// banListRead is long enough for the write policy to have read a change of its ban list, which it looks at once a
// second at most.
const banListRead = 2 * time.Second

// blobHouse is a blob server's store: the blobs it holds, each with its owners, by the server's own rules.
type blobHouse struct {
	disk  *blobstore.Disk
	index *blobstore.Index
	life  *bloblife.Lifecycle
}

// newBlobHouse opens an empty blobHouse that refuses what reader's ban list bans.
func newBlobHouse(t *testing.T, relay safetyRelay) blobHouse {
	t.Helper()
	reader := succeeded(banfile.OpenReader(relay.banList, reload.Options{Now: relay.clock.Now}))(t)
	disk := succeeded(blobstore.OpenDisk(t.TempDir()))(t)
	closing(t, disk.Close)
	index := succeeded(blobstore.OpenIndex(disk, journal.Options{Dir: t.TempDir(), Name: "blobs.journal"}))(t)
	closing(t, index.Close)
	life := succeeded(bloblife.New(bloblife.Options{Policy: bloblife.Policy{ServePending: true}, Bans: reader.List,
		Now: relay.clock.Now}))(t)
	return blobHouse{disk: disk, index: index, life: life}
}

// upload has key upload text as a blob, and gives its hash.
func (h blobHouse) upload(t *testing.T, key, text string) string {
	t.Helper()
	hash := hex.EncodeToString(digestOf(text))
	blob := contract.BlobRef{Hash: hash, Type: "image/jpeg", Size: int64(len(text))}
	if _, _, err := h.index.Update(hash, func(held bloblife.Record) (bloblife.Record, bloblife.Effects, error) {
		next, err := h.life.Upload(key, blob, held)
		if err != nil || held.Blob.Hash != "" {
			return next, bloblife.Effects{}, err
		}
		upload, err := h.disk.Create()
		if err != nil {
			return held, bloblife.Effects{}, err
		}
		defer func() { _ = upload.Discard() }()
		if _, err := upload.Write([]byte(text)); err != nil {
			return held, bloblife.Effects{}, err
		}
		return next, bloblife.Effects{}, upload.Commit(hash)
	}); err != nil {
		t.Fatalf("the upload: %v", err)
	}
	return hash
}

// Disown ends key's ownership of each blob it uploaded at or before until, as an owner's own delete does, so a blob
// goes once it has no owner left (executor.BlobOwners).
func (h blobHouse) Disown(_ context.Context, key string, until time.Time) error {
	for _, owned := range slices.Collect(h.index.Owned(key)) {
		if !until.IsZero() && owned.Stored.After(until) {
			continue
		}
		if _, _, err := h.index.Update(owned.Blob.Hash, func(held bloblife.Record) (bloblife.Record, bloblife.Effects,
			error) {
			return h.life.Delete(held, key)
		}); err != nil {
			return err
		}
	}
	return nil
}

// checkHolds checks whether the store holds the blob hash names, and its bytes.
func (h blobHouse) checkHolds(t *testing.T, what, hash string, want bool) {
	t.Helper()
	bytes, err := h.disk.Open(hash)
	if err == nil {
		_ = bytes.Close()
	}
	if recorded := h.index.Record(hash).Blob.Hash != ""; recorded != want || (err == nil) != want {
		t.Errorf("%s: recorded %t, its bytes there %t; want %t", what, recorded, err == nil, want)
	}
}

// deskHoldings says what the operator's stores hold beyond the relay's (rights.Holdings): the blobs a key owns.
type deskHoldings struct {
	blobs blobHouse
}

// Held gives none: the instance runs no write policy whose hold store the worker reads.
func (deskHoldings) Held(context.Context, cases.Case, string) ([]string, error) { return nil, nil }

// Blobs gives none: no case is traced to a blob.
func (deskHoldings) Blobs(context.Context, cases.Case) ([]string, error) { return nil, nil }

// Owned is the blobs key owns.
func (h deskHoldings) Owned(_ context.Context, key string) ([]string, error) {
	var owned []string
	for record := range h.blobs.index.Owned(key) {
		owned = append(owned, record.Blob.Hash)
	}
	return owned, nil
}

// unregistered is a relay that registers nothing of a key and labels nothing (rights.Registrations).
type unregistered struct{}

// About gives the zero Registration.
func (unregistered) About(context.Context, string) (rights.Registration, error) {
	return rights.Registration{}, nil
}

// unlabelled is an operator that labels nothing (rights.Labels).
type unlabelled struct{}

// About gives none.
func (unlabelled) About(context.Context, string) ([]nostr.Event, error) { return nil, nil }

// vanishFlow: a key asks every relay to vanish. Its events, the gift wraps to it and the blobs it alone owns go, and
// its request's case is decided; what others published, what's wrapped to them and a blob someone else uploaded too
// stay. A copy of one of its events sent again is refused, and one it writes after the request is taken.
func vanishFlow(t *testing.T, relay safetyRelay) {
	blobs := newBlobHouse(t, relay)
	desk := newSafetyDesk(t, relay, nil, blobs, plans.ModuleBlob)
	now := relay.clock.Now
	service := succeeded(rights.New(rights.Options{Instance: desk.instance, Cases: deskCases{desk.book},
		Executor: desk.executor, Material: rightsMaterial{deskMaterial{desk.material}}, Registrations: unregistered{},
		Labels: unlabelled{}, Holdings: deskHoldings{blobs}, Bans: desk.bans.List, Mailbox: desk.operator, Now: now}))(t)
	requests := desk.follow(t, nostr.Filter{Kinds: []nostr.Kind{vanishKind}})

	leaver, neighbour := nostrtest.NewSigner("leaver"), nostrtest.NewSigner("neighbour")
	note := func(by nostrtest.Signer, text string) nostr.Event {
		return signedBy(t, by, nostr.Event{CreatedAt: now().Unix(), Kind: noteKind, Content: text})
	}
	friend := contracttest.NewMailbox("friend", nil, now, wrap.Options{})
	letter := func(to string) nostr.Event {
		return succeeded(friend.Wrap(t.Context(), nostr.Event{CreatedAt: now().Unix(), Kind: 14,
			Tags: [][]string{{"p", to}}, Content: "Is it still for sale?"}, to))(t)
	}
	gone := []nostr.Event{note(leaver, "a note"), bicycle(t, relay, leaver), letter(leaver.PublicKey())}
	kept := []nostr.Event{note(neighbour, "a neighbour's note"), letter(neighbour.PublicKey())}
	for _, event := range slices.Concat(gone, kept) {
		publishTaken(t, relay, event)
	}
	own := blobs.upload(t, leaver.PublicKey(), "the leaver's photo")
	shared := blobs.upload(t, leaver.PublicKey(), "a photo both uploaded")
	blobs.upload(t, neighbour.PublicKey(), "a photo both uploaded")
	checkServed(t, relay, "before the request", true, slices.Concat(gone, kept)...)
	blobs.checkHolds(t, "before the request, the leaver's blob", own, true)

	relay.pass(banListRead) // so the blobs, dated to the second's fraction, are from before the request's second
	request := signedBy(t, leaver, nostr.Event{CreatedAt: now().Unix(), Kind: vanishKind,
		Tags: [][]string{{"relay", "ALL_RELAYS"}}})
	publishTaken(t, relay, request)
	number, err := service.Vanish(t.Context(), nextOf(t, requests))
	if err != nil {
		t.Fatalf("the request: %v", err)
	}

	if state := desk.stateOf(t, number); state != cases.Decided {
		t.Errorf("the request's case stands %s, want decided", state)
	}
	checkServed(t, relay, "the leaver's, and what's wrapped to them", false, gone...)
	checkServed(t, relay, "the neighbour's", true, kept...)
	blobs.checkHolds(t, "the leaver's blob", own, false)
	blobs.checkHolds(t, "the blob the neighbour uploaded too", shared, true)
	if owners := blobs.index.Record(shared).Owners; !slices.Equal(owners, []string{neighbour.PublicKey()}) {
		t.Errorf("the blob both uploaded has %d owners, want the neighbour alone", len(owners))
	}
	relay.pass(banListRead)
	publishRefused(t, relay, gone[0], "bans.vanished")
	publishRefused(t, relay, gone[1], "bans.vanished")
	checkServed(t, relay, "the leaver's, sent again", false, gone[:2]...)
	publishTaken(t, relay, note(leaver, "back again"))
}

// rightsMaterial is the operator's sealed store as the data-rights requests keep material in it (rights.Material).
type rightsMaterial struct {
	deskMaterial
}

// Read opens the material ref references, for the case numbered about, and says whether the store keeps it.
func (m rightsMaterial) Read(ctx context.Context, ref cases.SealedRef, about cases.TicketNumber) ([]byte, bool, error) {
	data, err := m.deskMaterial.Read(ctx, ref, about)
	if errors.Is(err, sealed.ErrNotFound) || errors.Is(err, sealed.ErrShredded) {
		return nil, false, nil
	}
	return data, err == nil, err
}

// crowdRules hold a listing once three people who count reported it for scam within a day, each attested, and known
// to the relay for a week before.
const crowdRules = `[{"name":"scam-crowd","reasons":["scam"],"reporters":3,"window":"24h","minReporterAge":"7d"}]`

// crowdFlow: people report one listing. Keys the relay never saw before don't count, however many and however
// attested; nor does a known key that isn't attested, nor one person reporting again. The report that makes three
// known, attested reporters holds the listing at once: the relay stops serving it, its case stands held, and the hold
// store keeps its only copy.
func crowdFlow(t *testing.T, relay safetyRelay) {
	var rules holds.Rules
	if err := json.Unmarshal([]byte(crowdRules), &rules); err != nil {
		t.Fatal(err)
	}
	desk := newSafetyDesk(t, relay, rules, nil, plans.ModulePolicy)
	reports := desk.follow(t, wrapsTo(desk.reports.PublicKey()))
	now := relay.clock.Now
	listing := bicycle(t, relay, nostrtest.NewSigner("seller"))
	publishTaken(t, relay, listing)

	sent := 0
	// report has the person seed names report the listing, over a connection attested for them or not.
	report := func(seed string, isAttested bool) intake.Result {
		t.Helper()
		sent++
		reporter := contracttest.NewMailbox(seed, nil, now, wrap.Options{})
		attested := ""
		if isAttested {
			attested = reporter.PublicKey()
		}
		publishTaken(t, relay, succeeded(reporter.Wrap(t.Context(), reportOf(listing, fmt.Sprintf("crowd-%d", sent),
			now()), desk.reports.PublicKey()))(t))
		return desk.take(t, nextOf(t, reports), attested)
	}
	// known has the relay have seen the person seed names a month ago.
	known := func(seed string) string {
		monthAgo := now().Add(-30 * 24 * time.Hour)
		relay.facts.Accept(policy.Input{Now: monthAgo, Event: signedBy(t, nostrtest.NewSigner(seed),
			nostr.Event{CreatedAt: monthAgo.Unix(), Kind: noteKind, Content: "hello"})})
		return seed
	}
	for _, step := range []struct {
		name, seed string
		isAttested bool
		outcome    intake.Outcome
	}{
		{"a new key", "new-1", true, intake.Opened},
		{"a second new key", "new-2", true, intake.Opened},
		{"a third new key", "new-3", true, intake.Opened},
		{"a fourth new key", "new-4", true, intake.Opened},
		{"a known key, not attested", known("unattested"), false, intake.Opened},
		{"a first known, attested key", known("known-1"), true, intake.Opened},
		{"a second", known("known-2"), true, intake.Opened},
		{"the second again", "known-2", true, intake.Repeated},
	} {
		result := report(step.seed, step.isAttested)
		if result.Outcome != step.outcome || result.Hold.Name != "" {
			t.Fatalf("%s: the report %s, held by %q; want it %s and no hold", step.name, result.Outcome,
				result.Hold.Name, step.outcome)
		}
		checkServed(t, relay, step.name, true, listing)
	}

	result := report(known("known-3"), true)
	if result.Hold.Name != "scam-crowd" {
		t.Fatalf("the third known, attested reporter's report is held by %q, want scam-crowd", result.Hold.Name)
	}
	if state := desk.stateOf(t, result.Number); state != cases.Held {
		t.Errorf("the case stands %s, want held", state)
	}
	checkServed(t, relay, "the listing held", false, listing)
	if _, isHeld := relay.facts.Held(listing.ID); !isHeld {
		t.Error("the hold store doesn't hold the listing")
	}
}

func TestAReportOpensACaseItsReporterCanNumberAndHearsBack(t *testing.T) {
	reportFlow(t, fakeSafetyRelay(t))
}

func TestARequestToVanishTakesAKeysEventsWrapsAndBlobs(t *testing.T) {
	vanishFlow(t, fakeSafetyRelay(t))
}

// TestEnoughKnownAttestedReportersHoldAListingAtOnce also sends the held listing again: the write policy, whose own
// facts hold it here, answers that it's held, and doesn't take it back.
func TestEnoughKnownAttestedReportersHoldAListingAtOnce(t *testing.T) {
	relay := fakeSafetyRelay(t)
	crowdFlow(t, relay)
	listing := bicycle(t, relay, nostrtest.NewSigner("seller"))
	publishRefused(t, relay, listing, "hold.scam")
}
