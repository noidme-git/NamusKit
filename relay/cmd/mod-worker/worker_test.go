package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/contract/contracttest"
	"github.com/noidme-git/NamusKit/relay/counts"
	"github.com/noidme-git/NamusKit/relay/executor"
	"github.com/noidme-git/NamusKit/relay/follow/followtest"
	"github.com/noidme-git/NamusKit/relay/intake"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/relaylink"
	"github.com/noidme-git/NamusKit/relay/sealed"
	"github.com/noidme-git/NamusKit/relay/spool"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/wrap"
)

// fakePublisher stands in for the relay the worker publishes to: it takes every event, and records it.
type fakePublisher struct {
	lock      sync.Mutex
	published []nostr.Event
}

// Publish records event.
func (f *fakePublisher) Publish(_ context.Context, event nostr.Event) error {
	f.lock.Lock()
	defer f.lock.Unlock()
	f.published = append(f.published, event)
	return nil
}

// events are the events published, in order.
func (f *fakePublisher) events() []nostr.Event {
	f.lock.Lock()
	defer f.lock.Unlock()
	return slices.Clone(f.published)
}

// fakeStore stands in for the relay's store as the executor changes it: it records each delete, and signals each
// on deleted.
type fakeStore struct {
	lock    sync.Mutex
	filters []nostr.Filter
	deleted chan struct{}
}

// newFakeStore makes a store that has deleted nothing.
func newFakeStore() *fakeStore {
	return &fakeStore{deleted: make(chan struct{}, 16)}
}

// Delete records filter.
func (f *fakeStore) Delete(_ context.Context, filter nostr.Filter) error {
	f.lock.Lock()
	f.filters = append(f.filters, filter)
	f.lock.Unlock()
	f.deleted <- struct{}{}
	return nil
}

// Import takes nothing: no test here imports.
func (f *fakeStore) Import(context.Context, []byte) error {
	return nil
}

// deletes are the filters deleted by, in order.
func (f *fakeStore) deletes() []nostr.Filter {
	f.lock.Lock()
	defer f.lock.Unlock()
	return slices.Clone(f.filters)
}

// counted is a tally that counts what a test's worker counts, by name, for the test to read, and passes each count on
// to the worker's counts as the command makes them, whose hour's lines go to the worker's log; it fails the test on a
// name the worker's counts weren't given, as package counts refuses one.
type counted struct {
	t      *testing.T
	lock   sync.Mutex
	counts map[string]int
	hourly *counts.Counts // the worker's counts, as the command makes them
	added  chan struct{}  // holds a token once a count was added since waitFor last looked
}

// newCounted makes a tally that has counted nothing, failing t on a name that isn't one of countNames, with the
// worker's counts on clock, which write their hour's lines to log.
func newCounted(t *testing.T, clock counts.Clock, log func(line string)) *counted {
	t.Helper()
	hourly, err := newCounts(clock, log)
	if err != nil {
		t.Fatal(err)
	}
	return &counted{t: t, counts: map[string]int{}, hourly: hourly, added: make(chan struct{}, 1)}
}

// Add adds n to the count of name.
func (c *counted) Add(name string, n int) {
	if !slices.Contains(countNames(), name) {
		c.t.Errorf("the worker counted %q, a name its counts weren't given", name)
		return
	}
	c.hourly.Add(name, n)
	c.lock.Lock()
	c.counts[name] += n
	c.lock.Unlock()
	select {
	case c.added <- struct{}{}:
	default:
	}
}

// waitFor waits until the count of name is at least n, and fails t when it isn't within ten seconds.
func (c *counted) waitFor(t *testing.T, name string, n int) {
	t.Helper()
	limit := time.After(10 * time.Second)
	for c.of(name) < n {
		select {
		case <-c.added:
		case <-limit:
			t.Fatalf("the worker counted %d %s, want %d", c.of(name), name, n)
		}
	}
}

// of is the count of name.
func (c *counted) of(name string) int {
	c.lock.Lock()
	defer c.lock.Unlock()
	return c.counts[name]
}

// lines keeps the lines a test's worker logs, and tells waitFor of each as it comes.
type lines struct {
	lock  sync.Mutex
	kept  []string
	added chan struct{} // holds a token once a line was kept since waitFor last looked
}

// newLines makes a log that has kept no line.
func newLines() *lines {
	return &lines{added: make(chan struct{}, 1)}
}

// add keeps line.
func (l *lines) add(line string) {
	l.lock.Lock()
	l.kept = append(l.kept, line)
	l.lock.Unlock()
	select {
	case l.added <- struct{}{}:
	default:
	}
}

// all are the lines kept, in order.
func (l *lines) all() []string {
	l.lock.Lock()
	defer l.lock.Unlock()
	return slices.Clone(l.kept)
}

// waitFor waits until a line that match takes has been kept, and fails t when none has within ten seconds: what
// names the line in its failure.
func (l *lines) waitFor(t *testing.T, what string, match func(line string) bool) {
	t.Helper()
	limit := time.After(10 * time.Second)
	for !slices.ContainsFunc(l.all(), match) {
		select {
		case <-l.added:
		case <-limit:
			t.Fatalf("the worker never logged %s: %q", what, l.all())
		}
	}
}

// writeFile writes contents to path, making its folder.
func writeFile(t *testing.T, path, contents string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(contents), 0o600); err != nil {
		t.Fatal(err)
	}
}

// edit is a change a test makes to one of the files writeSetting writes: in file, each text to replace, then what
// replaces it.
type edit struct {
	file    string
	changes []string
}

// apply makes the edit to the file in dir, failing t when the file holds no text it's to replace.
func (e edit) apply(t *testing.T, dir string) {
	t.Helper()
	path := filepath.Join(dir, e.file)
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	text := string(data)
	for index := 0; index+1 < len(e.changes); index += 2 {
		if !strings.Contains(text, e.changes[index]) {
			t.Fatalf("%s holds no %s", e.file, e.changes[index])
		}
		text = strings.Replace(text, e.changes[index], e.changes[index+1], 1)
	}
	writeFile(t, path, text)
}

// The reason, the clock class and the subject the tests' reports and drafts give.
const (
	scamReason = "scam"
	standard   = "standard"
)

// writeSetting writes, in dir, the worker's configuration, its instance file, its moderation profile, the
// operator's catalogue, the notices' templates in English, and its key files, and returns the configuration's path.
func writeSetting(t *testing.T, dir string) string {
	t.Helper()
	alertFiles := []keyFile{{alertWebhookSecret, []byte(placeholderWebhook + "\n")}}
	keys := writeKeyFiles(t, dir, append(testKeyFiles(), alertFiles...), nil)
	secrets := []string{}
	for _, name := range []string{operatorSecret, reportSecret, auditSecret, masterSecret, evidenceSecret,
		alertWebhookSecret} {
		secrets = append(secrets, `"`+name+`": "`+keys[name]+`"`)
	}
	writeFile(t, filepath.Join(dir, "instance.json"), `{"v": 1, "name": "sample",
		"host": {"provider": "example-cloud", "region": "region-1", "size": "small"},
		"hostnames": ["relay.example.org"],
		"modules": [{"module": "moderation", "data": "`+filepath.Join(dir, "data")+`",
			"profile": "moderation.json", "retention": {"cases": "30d", "evidence": "180d"}}],
		"secrets": {`+strings.Join(secrets, ", ")+`}}`)
	writeFile(t, filepath.Join(dir, "moderation.json"), `{"v": 1,
		"keys": {"operator": "#secret:operator-key", "report": "#secret:report-key", "audit": "#secret:audit-key",
			"master": "#secret:master-key", "evidence": "#secret:evidence-key"},
		"catalogue": "catalogue.json",
		"clocks": {"standard": {"acknowledgeWithin": "1d", "resolveWithin": "15d"}},
		"notices": {"templates": "notices", "fallback": ["en"]},
		"alerts": {"rota": "rota.json", "webhook": {"url": "#secret:alert-webhook"}}}`)
	writeFile(t, filepath.Join(dir, "rota.json"), `{"zone": "UTC",
		"shifts": [{"starts": "00:00", "ends": "00:00", "onCall": ["on-call-1"]}],
		"routes": {"warn": {"to": ["desk"]}, "page": {"toOnCall": true},
			"missed": {"to": ["officer"], "toOnCall": true}}}`)
	writeFile(t, filepath.Join(dir, "catalogue.json"), `{"v": 1, "version": 1, "issuedDate": 1800000000,
		"languages": ["en"],
		"reasons": [{"id": "scam", "title": {"en": "Scam or fraud"}, "subjects": ["item", "message"],
			"clockID": "standard"}],
		"clocks": [{"id": "standard", "acknowledgeWithin": 86400, "resolveWithin": 1296000}]}`)
	for _, name := range []string{"author-removed", "author-held", "author-approved", "reporter-acknowledged",
		"reporter-removed", "reporter-held", "reporter-approved"} {
		writeFile(t, filepath.Join(dir, "notices", "en", name+".tmpl"), name+" {{.Ticket}}")
	}
	if err := os.MkdirAll(filepath.Join(dir, "drafts"), 0o700); err != nil {
		t.Fatal(err)
	}
	path := filepath.Join(dir, "mod-worker.json")
	writeFile(t, path, `{"v": 1, "instance": "instance.json",
		"relay": {"url": "ws://[::1]:7777/", "maxMessage": 131072, "socketOnly": true},
		"store": ["/usr/local/bin/relay-store"], "drafts": "`+filepath.Join(dir, "drafts")+`",
		"bans": "`+filepath.Join(dir, "bans")+`"}`)
	return path
}

// running is a worker opened from the files writeSetting writes, on fakes of the relay.
type running struct {
	opened    *opened
	dir       string // where writeSetting wrote its files
	path      string // the configuration's path
	clock     *testkit.ManualClock
	source    *followtest.Source
	publisher *fakePublisher
	store     *fakeStore
	tally     *counted
	log       *lines // what the worker logs: its modules' lines, its own, and its counts' hour's lines
	reportKey string
	stop      func() // stops the worker, once start has started it
}

// openTestWorker opens a worker from the files writeSetting writes in a new folder, changed by edits, on fakes of
// the relay, and closes it when the test ends.
func openTestWorker(t *testing.T, edits ...edit) *running {
	t.Helper()
	r, err := openEditedWorker(t, edits...)
	if err != nil {
		t.Fatalf("openWorker: %v", err)
	}
	return r
}

// openEditedWorker is openTestWorker, but returns the error openWorker refuses the setting with.
func openEditedWorker(t *testing.T, edits ...edit) (*running, error) {
	t.Helper()
	r := &running{dir: testkit.TempDir(t, nil), clock: testkit.NewManualClock(start), source: followtest.NewSource(),
		publisher: &fakePublisher{}, store: newFakeStore(), log: newLines(), stop: func() {}}
	r.tally = newCounted(t, r.clock, r.log.add)
	r.path = writeSetting(t, r.dir)
	for _, e := range edits {
		e.apply(t, r.dir)
	}
	if err := r.open(t); err != nil {
		return nil, err
	}
	t.Cleanup(func() {
		r.stop()
		if r.opened == nil {
			return
		}
		if err := r.opened.close(); err != nil {
			t.Errorf("close: %v", err)
		}
	})
	return r, nil
}

// open opens the worker from the setting at r's path, its notifier as the command makes it, on r's fakes of the
// relay, and returns the error openWorker refuses the setting with.
func (r *running) open(t *testing.T) error {
	t.Helper()
	s, err := readSetting(r.path)
	if err != nil {
		t.Fatalf("readSetting: %v", err)
	}
	keys, err := loadKeys(s.scope, s.profile.Keys, testkit.Random("keys"))
	if err != nil {
		t.Fatalf("loadKeys: %v", err)
	}
	alerts, err := notifierFor(s)
	if err != nil {
		t.Fatalf("notifierFor: %v", err)
	}
	r.reportKey = keys.report.PublicKey()
	r.opened, err = openWorker(s, keys, parts{link: relaylink.Link{Live: r.source}, publisher: r.publisher,
		store: r.store, notifier: alerts, clock: r.clock, random: testkit.Random("worker"), tally: r.tally,
		log: r.log.add})
	return err
}

// reopen stops the worker, closes it, and opens it again from the same setting and folders, as a restart does.
func (r *running) reopen(t *testing.T) error {
	t.Helper()
	r.stop()
	if err := r.opened.close(); err != nil {
		return err
	}
	r.opened = nil
	return r.open(t)
}

// start runs the worker, and its counts beside it, as the command runs them, until stop, or the test's end.
func (r *running) start() {
	ctx, cancel := context.WithCancel(context.Background())
	var group sync.WaitGroup
	group.Go(func() { _ = r.opened.run(ctx, r.log.add) })
	group.Go(func() { r.tally.hourly.Run(ctx) })
	var once sync.Once
	r.stop = func() {
		once.Do(func() {
			cancel()
			group.Wait()
		})
	}
}

// waitForDelete waits until the worker's executor target has deleted once more.
func (r *running) waitForDelete(t *testing.T) {
	t.Helper()
	select {
	case <-r.store.deleted:
	case <-time.After(10 * time.Second):
		t.Fatal("the worker never deleted the report's wrap")
	}
}

// itemReport is a report, under id, about a seller's listing, for scam, as a reporter's device writes it.
func itemReport(id string) nostr.Event {
	seller := nostrtestKey("seller")
	return nostr.Event{CreatedAt: start.Unix(), Kind: intake.KindReport, Tags: [][]string{
		{"a", "30402:" + seller + ":bicycle", "spam"}, {"p", seller}, {"reason", scamReason}, {"report", id}},
		Content: "Asked me to pay outside the app"}
}

// nostrtestKey is the public key of the mailbox seed works out.
func nostrtestKey(seed string) string {
	return contracttest.NewMailbox(seed, nil, func() time.Time { return start }, wrap.Options{}).PublicKey()
}

// TestAReportIsCarriedToAnAcknowledgedCase: a report a person's device wraps to the report key, and the relay takes,
// is followed, opens its case, and is answered at once from the operator's key, gift-wrapped to the key the report
// came from, with the ticket's number, its state and the report's digest as recorded; its case moves to
// acknowledged; and last the wrap is deleted from the relay's store, so the relay keeps no copy of it.
func TestAReportIsCarriedToAnAcknowledgedCase(t *testing.T) {
	r := openTestWorker(t)
	r.start()
	reporter := contracttest.NewMailbox("reporter", nil, r.clock.Now, wrap.Options{})
	const reportID = "report-1"
	report, err := reporter.Wrap(context.Background(), itemReport(reportID), r.reportKey)
	if err != nil {
		t.Fatal(err)
	}
	r.source.Publish(report)
	r.waitForDelete(t)
	r.stop()

	number := cases.TicketNumberOf(reportID)
	file, found := r.opened.worker.cases.Get(number)
	if !found {
		t.Fatal("the report opened no case")
	}
	if file.Case.State() != cases.Acknowledged {
		t.Errorf("the case stands %s, want acknowledged", file.Case.State())
	}
	published := r.publisher.events()
	if len(published) != 1 {
		t.Fatalf("%d events published, want the reporter's update alone", len(published))
	}
	update, err := reporter.Unwrap(context.Background(), published[0])
	if err != nil {
		t.Fatalf("the reporter can't open the update: %v", err)
	}
	rumor := update.Rumor
	if rumor.Kind != 14 || !slices.Equal(rumor.TagValues("ticket"), []string{number.String()}) ||
		!slices.Equal(rumor.TagValues("state"), []string{string(cases.TicketAcknowledged)}) ||
		len(rumor.TagValues("digest")) != 1 || len(rumor.TagValues("digest")[0]) != 64 ||
		!slices.Equal(rumor.TagValues("p"), []string{reporter.PublicKey()}) {
		t.Errorf("the update is kind %d with tags %v; want a private message with the ticket, acknowledged, and "+
			"the digest, to the reporter", rumor.Kind, rumor.Tags)
	}
	if rumor.PubKey != nostrtestKey(operatorSeed) {
		t.Error("the update isn't from the operator's key")
	}
	if deletes := r.store.deletes(); len(deletes) != 1 || !slices.Equal(deletes[0].IDs, []string{report.ID}) ||
		len(deletes[0].Kinds)+len(deletes[0].Authors)+len(deletes[0].Tags) > 0 {
		t.Errorf("the store deleted by %+v, want the report's wrap by its ID alone", deletes)
	}
}

// TestADraftIsCarriedToAnAcknowledgedCase: a draft one of the relay's services writes to the spool opens its case,
// which moves to acknowledged at once, as no reporter waits on it; the draft is acknowledged, which removes it from
// the spool; and nothing is published or deleted, as a draft comes in no wrap and has no reporter.
func TestADraftIsCarriedToAnAcknowledgedCase(t *testing.T) {
	r := openTestWorker(t)
	drafts, err := spool.Open(filepath.Join(r.dir, "drafts"))
	if err != nil {
		t.Fatal(err)
	}
	defer drafts.Close()
	draft := contract.TicketDraft{Subject: contract.Ref{Type: contract.RefBlob, Value: strings.Repeat("9f", 32)},
		ReasonID: "blob.report", Class: standard, Source: "blob.server", At: start}
	name, err := drafts.Put(draft)
	if err != nil {
		t.Fatal(err)
	}
	if err := r.opened.worker.takeDrafts(context.Background()); err != nil {
		t.Fatalf("takeDrafts: %v", err)
	}
	file, found := r.opened.worker.cases.Get(cases.TicketNumberOf(cases.DraftIDPrefix + name))
	if !found || file.Case.State() != cases.Acknowledged {
		t.Errorf("the draft's case: found %t, standing %s; want it acknowledged", found, file.Case.State())
	}
	if left, err := drafts.List(); err != nil || len(left) != 0 {
		t.Errorf("the spool holds %d drafts (%v), want none: the draft is acknowledged", len(left), err)
	}
	if len(r.publisher.events()) != 0 || len(r.store.deletes()) != 0 {
		t.Errorf("%d events published and %d deletes for a draft, want none", len(r.publisher.events()),
			len(r.store.deletes()))
	}
}

// holdingAtOnce gives the worker a rule that holds a report for scam at once, for the queue "market", on an instance
// whose write policy keeps the hold store.
func holdingAtOnce() []edit {
	return []edit{withPolicy(), {"moderation.json", []string{`"catalogue": "catalogue.json",`,
		`"catalogue": "catalogue.json",
		"holds": [{"name": "market-scams", "reasons": ["scam"], "reporters": 0, "queue": "market"}],`}}}
}

// takeHeldReport gives r's worker, which holdingAtOnce edited, a report, under id, about a listing the relay stores,
// and returns the report's wrap once the worker has taken it.
func takeHeldReport(t *testing.T, r *running, id string) nostr.Event {
	t.Helper()
	ctx := context.Background()
	listing, err := nostrtest.NewSigner("seller").Sign(ctx, nostr.Event{CreatedAt: start.Add(-time.Hour).Unix(),
		Kind: 30402, Tags: [][]string{{"d", "bicycle"}}, Content: "A bicycle"})
	if err != nil {
		t.Fatal(err)
	}
	r.source.Store(listing)
	reporter := contracttest.NewMailbox("reporter", nil, r.clock.Now, wrap.Options{})
	report, err := reporter.Wrap(ctx, itemReport(id), r.reportKey)
	if err != nil {
		t.Fatal(err)
	}
	if err := r.opened.worker.takeWrap(ctx, report); err != nil {
		t.Fatalf("takeWrap: %v", err)
	}
	return report
}

// refusingRunner is an executor that refuses each plan with err, running nothing.
type refusingRunner struct {
	err error
}

// Run refuses the plan.
func (r refusingRunner) Run(context.Context, plans.Plan) error {
	return r.err
}

// TestAHoldOfACaseStaffDecidedMeanwhileIsDone: an automatic hold whose case staff decided while its plan was made, so
// the executor refuses it before anything of it runs, is done, as their decision stands: it counts neither as run nor
// as stuck, and the report's wrap is deleted.
func TestAHoldOfACaseStaffDecidedMeanwhileIsDone(t *testing.T) {
	r := openTestWorker(t, holdingAtOnce()...)
	r.opened.worker.executor = refusingRunner{fmt.Errorf("%w: %w", executor.ErrStale, cases.NotAMove)}
	report := takeHeldReport(t, r, "report-decided")
	tallied := [...]int{r.tally.of("steps.stuck"), r.tally.of("holds.run"), r.tally.of("wraps.deleted")}
	if tallied != [...]int{0, 0, 1} {
		t.Errorf("counted %v steps stuck, holds run and wraps deleted; want [0 0 1]", tallied)
	}
	if deletes := r.store.deletes(); len(deletes) != 1 || !slices.Equal(deletes[0].IDs, []string{report.ID}) {
		t.Errorf("the store deleted by %d filters; want the report's wrap alone", len(deletes))
	}
}

// TestAStuckHoldStillDeletesTheWrap: a report an automatic hold rule holds, on an instance whose write policy keeps
// the hold store, is answered, and its case acknowledged and referred to the rule's queue; the hold's plan needs the
// hold store, which the worker has no way to reach, so the hold is counted as stuck and nothing of the subject is
// touched; and the report's wrap is still deleted, as taking it again can't mend the hold: staff see the case in the
// rule's queue.
func TestAStuckHoldStillDeletesTheWrap(t *testing.T) {
	r := openTestWorker(t, holdingAtOnce()...)
	const reportID = "report-held"
	report := takeHeldReport(t, r, reportID)

	file, found := r.opened.worker.cases.Get(cases.TicketNumberOf(reportID))
	if !found || file.Case.State() != cases.Acknowledged || file.Queue != "market" {
		t.Errorf("the case: found %t, standing %s, in the queue %q; want it acknowledged, in the rule's queue",
			found, file.Case.State(), file.Queue)
	}
	tallied := [...]int{r.tally.of("updates.sent"), r.tally.of("steps.stuck"), r.tally.of("holds.run"),
		r.tally.of("wraps.deleted")}
	if tallied != [...]int{1, 1, 0, 1} {
		t.Errorf("counted %v updates sent, steps stuck, holds run and wraps deleted; want [1 1 0 1]", tallied)
	}
	if deletes := r.store.deletes(); len(deletes) != 1 || !slices.Equal(deletes[0].IDs, []string{report.ID}) {
		t.Errorf("the store deleted by %d filters; want the report's wrap alone, and nothing of the listing",
			len(deletes))
	}
}

// TestEachClassTheCatalogueNamesHasAClock: a profile that gives no clock for a class the catalogue's reasons name is
// refused as the worker opens, naming the class, as that class's cases would open with no time they're due by.
func TestEachClassTheCatalogueNamesHasAClock(t *testing.T) {
	_, err := openEditedWorker(t, edit{"moderation.json", []string{`"clocks": {"standard": `, `"clocks": {"urgent": `}})
	if !errors.Is(err, errNoClock) || !strings.HasSuffix(err.Error(), ": "+standard) {
		t.Fatalf("openWorker = %v, want errNoClock naming %s", err, standard)
	}
}

// TestTheStoresKeepNoMaterialPastItsRetention: each round of upkeep leaves the case journal's lines signed; once the
// instance's retention for cases has passed, it shreds a case's material, and the journal records the case as
// shredded, so it names none of it; and material a legal hold keeps longer is kept, its case still naming it, until
// the hold ends, when its case is recorded shredded too.
func TestTheStoresKeepNoMaterialPastItsRetention(t *testing.T) {
	r := openTestWorker(t)
	ctx := context.Background()
	var numbers []cases.TicketNumber
	for _, seed := range []string{"reporter", "second-reporter"} {
		reporter := contracttest.NewMailbox(seed, nil, r.clock.Now, wrap.Options{})
		id := "report-by-" + seed
		report, err := reporter.Wrap(ctx, itemReport(id), r.reportKey)
		if err != nil {
			t.Fatal(err)
		}
		if err := r.opened.worker.takeWrap(ctx, report); err != nil {
			t.Fatalf("takeWrap: %v", err)
		}
		numbers = append(numbers, cases.TicketNumberOf(id))
	}
	book, material := r.opened.worker.cases, r.opened.material
	held, found := book.Get(numbers[1])
	if !found || len(held.Case.Evidence) != 1 || held.Case.Reporter == "" {
		t.Fatalf("the case: found %t, naming %d pieces of evidence and reporter %t; want one, and the reporter's "+
			"contact", found, len(held.Case.Evidence), held.Case.Reporter != "")
	}
	evidence := sealed.Ref(held.Case.Evidence[0])
	if err := material.Hold(evidence, start.Add(60*24*time.Hour), "staff:counsel", readReason(numbers[1])); err != nil {
		t.Fatal(err)
	}
	journalPath := filepath.Join(r.dir, "data", casesFolder, casesFile)

	for _, round := range []struct {
		after    time.Duration // since the start
		shredded []bool        // whether each case stands shredded
	}{{0, []bool{false, false}}, {30 * 24 * time.Hour, []bool{true, false}}, {60 * 24 * time.Hour, []bool{true, true}}} {
		r.clock.Advance(start.Add(round.after).Sub(r.clock.Now()))
		if err := r.opened.keep(); err != nil {
			t.Fatalf("after %s, keep: %v", round.after, err)
		}
		for index, number := range numbers {
			file, _ := book.Get(number)
			isShredded := !file.Shredded.IsZero() && file.Case.Reporter == "" && file.Case.Evidence == nil
			if isShredded != round.shredded[index] || !isShredded && (file.Case.Reporter == "" ||
				len(file.Case.Evidence) != 1) {
				t.Errorf("after %s, case %d stands shredded %t, naming %d pieces of evidence and reporter %t; "+
					"want shredded %t", round.after, index, isShredded, len(file.Case.Evidence),
					file.Case.Reporter != "", round.shredded[index])
			}
		}
		if _, err := material.Get(evidence, "staff:counsel", readReason(numbers[1])); errors.Is(err, sealed.ErrShredded) !=
			round.shredded[1] {
			t.Errorf("after %s, reading the held evidence gives %v", round.after, err)
		}
		if op := lastOp(t, journalPath); op != "checkpoint" {
			t.Errorf("after %s, the journal's last line is a %q, want the checkpoint that signs those before it",
				round.after, op)
		}
	}
}

// lastOp is the op of the last line of the journal at path.
func lastOp(t *testing.T, path string) string {
	t.Helper()
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	written := strings.Split(strings.TrimSpace(string(data)), "\n")
	var line struct {
		Op string `json:"op"`
	}
	if err := json.Unmarshal([]byte(written[len(written)-1]), &line); err != nil {
		t.Fatal(err)
	}
	return line.Op
}
