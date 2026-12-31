package rights_test

import (
	"context"
	"errors"
	"fmt"
	"maps"
	"slices"
	"strconv"
	"sync"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/contract/contracttest"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/rights"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/wrap"
)

// thisRelay is the link the instance's relay answers at.
const thisRelay = "wss://relay.example.org"

// errNumberTaken is the fake case store's refusal of a case whose ticket number another holds.
var errNumberTaken = errors.New("fake cases: a ticket number another case holds")

// fakeCases is the operator's case store, in memory: it opens cases on its table at its clock's time, finds them by
// number and moves them, and finds the cases about a key by the owners each subject gives (a key, an address's
// author) and those a test traces, as the case journal's index does; and it keeps the blobs traced to each case.
type fakeCases struct {
	lock        sync.Mutex
	table       cases.Table
	now         func() time.Time
	held        map[cases.TicketNumber]cases.Case
	order       []cases.TicketNumber
	traced      map[cases.TicketNumber][]string
	tracedBlobs map[cases.TicketNumber][]string
}

func newFakeCases(table cases.Table, now func() time.Time) *fakeCases {
	return &fakeCases{table: table, now: now, held: map[cases.TicketNumber]cases.Case{},
		traced: map[cases.TicketNumber][]string{}, tracedBlobs: map[cases.TicketNumber][]string{}}
}

func (f *fakeCases) Open(ctx context.Context, c cases.Case) (cases.Case, error) {
	f.lock.Lock()
	defer f.lock.Unlock()
	number := cases.TicketNumberOf(c.ID)
	if _, taken := f.held[number]; taken {
		return cases.Case{}, errNumberTaken
	}
	opened, err := cases.Open(c, f.now(), f.table)
	if err != nil {
		return cases.Case{}, err
	}
	f.held[number] = opened
	f.order = append(f.order, number)
	return opened, nil
}

func (f *fakeCases) Find(ctx context.Context, n cases.TicketNumber) (cases.Case, bool, error) {
	f.lock.Lock()
	defer f.lock.Unlock()
	c, found := f.held[n]
	return c, found, nil
}

func (f *fakeCases) Move(ctx context.Context, n cases.TicketNumber, to cases.State) (cases.Case, error) {
	f.lock.Lock()
	defer f.lock.Unlock()
	c, found := f.held[n]
	if !found {
		return cases.Case{}, errors.New("fake cases: no such case")
	}
	moved, err := c.Move(to, f.now())
	if err != nil {
		return cases.Case{}, err
	}
	f.held[n] = moved
	return moved, nil
}

func (f *fakeCases) About(ctx context.Context, key string) ([]cases.Case, error) {
	f.lock.Lock()
	defer f.lock.Unlock()
	var about []cases.Case
	for _, number := range f.order {
		c := f.held[number]
		owners := slices.Clone(f.traced[number])
		switch c.Subject.Type {
		case cases.SubjectKey:
			owners = append(owners, c.Subject.Value)
		case cases.SubjectAddress:
			if address, err := nostr.ParseAddress(c.Subject.Value); err == nil {
				owners = append(owners, address.PubKey)
			}
		}
		if slices.Contains(owners, key) {
			about = append(about, c)
		}
	}
	return about, nil
}

// put opens c in the store, moved through states, as a case the operator opened before the test: its trail and
// due times are its own.
func (f *fakeCases) put(t *testing.T, c cases.Case, through ...cases.State) cases.Case {
	t.Helper()
	opened, err := f.Open(context.Background(), c)
	for _, state := range through {
		if err == nil {
			opened, err = f.Move(context.Background(), cases.TicketNumberOf(c.ID), state)
		}
	}
	if err != nil {
		t.Fatalf("putting a case in the store: %v", err)
	}
	return opened
}

// trace adds key to the owners of the case numbered n, as a program traces an event's author.
func (f *fakeCases) trace(n cases.TicketNumber, key string) {
	f.lock.Lock()
	defer f.lock.Unlock()
	f.traced[n] = append(f.traced[n], key)
}

// traceBlob adds hash to the blobs the case numbered n holds, as a program traces the photos an event names.
func (f *fakeCases) traceBlob(n cases.TicketNumber, hash string) {
	f.lock.Lock()
	defer f.lock.Unlock()
	f.tracedBlobs[n] = append(f.tracedBlobs[n], hash)
}

// blobsOf is the blobs the case numbered n holds, as the case journal's index traces them: a blob subject's own, then
// those a test traced.
func (f *fakeCases) blobsOf(n cases.TicketNumber) []string {
	f.lock.Lock()
	defer f.lock.Unlock()
	var blobs []string
	if subject := f.held[n].Subject; subject.Type == cases.SubjectBlob {
		blobs = append(blobs, subject.Value)
	}
	return append(blobs, f.tracedBlobs[n]...)
}

// get is the case numbered n, as the store holds it.
func (f *fakeCases) get(n cases.TicketNumber) cases.Case {
	f.lock.Lock()
	defer f.lock.Unlock()
	return f.held[n]
}

// fakeRelay is a relay and the services beside it, in memory, as a vanishing's plan acts on them: the relay's
// events, the blob server's owners, the policy's first-seen rows, quotas and hold store, search, the push relay's
// passes, the ban file and the evidence store. Its Run runs a plan's steps on them, as each step's kind says (package
// plans), and moves the plan's case in its case store, or runs nothing when the case can't make that move, as the
// executor does.
type fakeRelay struct {
	lock        sync.Mutex
	now         func() time.Time
	cases       *fakeCases
	events      []nostr.Event
	blobs       map[string][]upload // by hash
	firstSeen   map[string]time.Time
	quotas      map[string]int
	held        map[string]heldEvent // the policy's hold store, by the event's ID
	search      map[string]bool
	passes      map[string]bool
	banFile     []byte
	sealed      map[string][]string // the IDs of the events sealed for each ticket
	sealedBlobs map[string][]string // the hashes of the blobs sealed for each ticket
	ran         []plans.Plan
	meanwhile   func() // what happens once, after the next plan was made and before it runs; nil for nothing
}

// heldEvent is an event the hold store holds, and the ticket number of the case its hold is for.
type heldEvent struct {
	event  nostr.Event
	ticket string
}

// upload is a key's ownership of a blob, and when it uploaded it.
type upload struct {
	key string
	at  time.Time
}

func newFakeRelay(now func() time.Time, store *fakeCases) *fakeRelay {
	return &fakeRelay{now: now, cases: store, blobs: map[string][]upload{}, firstSeen: map[string]time.Time{},
		quotas: map[string]int{}, held: map[string]heldEvent{}, search: map[string]bool{}, passes: map[string]bool{},
		sealed: map[string][]string{}, sealedBlobs: map[string][]string{}}
}

// Run runs plan on the relay, step by step, as an executor does.
func (f *fakeRelay) Run(ctx context.Context, plan plans.Plan) error {
	if happens := f.meanwhile; happens != nil {
		f.meanwhile = nil
		happens()
	}
	f.lock.Lock()
	defer f.lock.Unlock()
	if last := plan.Steps[len(plan.Steps)-1]; last.Kind == plans.KindMove {
		number, err := cases.ParseTicketNumber(plan.Ticket)
		if err != nil {
			return err
		}
		if !cases.CanMove(f.cases.get(number).State(), last.To) {
			return fmt.Errorf("fake relay: a plan for a case that moved on: %w", cases.NotAMove)
		}
	}
	f.ran = append(f.ran, plan)
	for _, step := range plan.Steps {
		if err := f.run(ctx, plan, step); err != nil {
			return err
		}
	}
	return nil
}

// run runs one step of plan.
func (f *fakeRelay) run(ctx context.Context, plan plans.Plan, step plans.Step) error {
	switch step.Kind {
	case plans.KindDeny:
		var entries []bans.Entry
		for _, ban := range step.Bans {
			entries = append(entries, bans.Entry{Subject: ban.Type, Value: ban.Value, Why: plan.Why,
				Ticket: plan.Ticket, At: ban.At})
		}
		return f.appendBans(entries)
	case plans.KindSeal:
		for _, event := range f.events {
			if f.names(step, event) {
				f.sealed[step.Ticket] = append(f.sealed[step.Ticket], event.ID)
			}
		}
		for _, id := range step.Events {
			if _, isHeld := f.held[id]; isHeld {
				f.sealed[step.Ticket] = append(f.sealed[step.Ticket], id)
			}
		}
		for _, hash := range step.Blobs {
			if _, isKept := f.blobs[hash]; isKept {
				f.sealedBlobs[step.Ticket] = append(f.sealedBlobs[step.Ticket], hash)
			}
		}
	case plans.KindDeleteEvents:
		f.events = slices.DeleteFunc(f.events, func(event nostr.Event) bool { return f.names(step, event) })
	case plans.KindDeleteBlobs:
		for hash, owners := range f.blobs {
			owners = slices.DeleteFunc(owners, func(u upload) bool {
				return slices.Contains(step.Keys, u.key) && (step.Until.IsZero() || !u.at.After(step.Until))
			})
			if len(owners) == 0 || slices.Contains(step.Blobs, hash) {
				delete(f.blobs, hash)
			} else {
				f.blobs[hash] = owners
			}
		}
	case plans.KindForget:
		for _, key := range step.Keys {
			switch step.Module {
			case plans.ModulePolicy:
				delete(f.firstSeen, key)
				delete(f.quotas, key)
				maps.DeleteFunc(f.held, func(_ string, held heldEvent) bool { return held.event.PubKey == key })
			case plans.ModulePush:
				delete(f.passes, key)
			}
		}
	case plans.KindEvict:
		for _, key := range step.Keys {
			delete(f.search, key)
		}
	case plans.KindMove:
		number, err := cases.ParseTicketNumber(plan.Ticket)
		if err == nil {
			_, err = f.cases.Move(ctx, number, step.To)
		}
		return err
	default:
		return fmt.Errorf("fake relay: a step a vanishing doesn't take: %s", step.Kind)
	}
	return nil
}

// names reports whether a seal or delete-events step names event: by its ID, its address, its author, or, for a
// gift wrap, the key it's tagged to; by key, only when dated at or before the step's until, when it gives one.
func (f *fakeRelay) names(step plans.Step, event nostr.Event) bool {
	inTime := step.Until.IsZero() || event.CreatedAt <= step.Until.Unix()
	address, isAddressable := event.Address()
	switch {
	case slices.Contains(step.Events, event.ID):
		return true
	case isAddressable && slices.Contains(step.Addresses, address.String()):
		return true
	case slices.Contains(step.Keys, event.PubKey) && inTime:
		return true
	}
	return event.Kind == 1059 && inTime && slices.ContainsFunc(event.TagValues("p"), func(key string) bool {
		return slices.Contains(step.WrapsTo, key)
	})
}

// appendBans adds entries to the ban file, each dated now when it gives no date. The caller holds the lock.
func (f *fakeRelay) appendBans(entries []bans.Entry) error {
	for i := range entries {
		if entries[i].At.IsZero() {
			entries[i].At = f.now()
		}
	}
	lines, err := bans.Parse(f.banFile).Append(entries...)
	if err == nil {
		f.banFile = append(f.banFile, lines...)
	}
	return err
}

// ban adds entries to the ban file, as the operator entered them before the test.
func (f *fakeRelay) ban(t *testing.T, entries ...bans.Entry) {
	t.Helper()
	f.lock.Lock()
	defer f.lock.Unlock()
	if err := f.appendBans(entries); err != nil {
		t.Fatalf("banning: %v", err)
	}
}

// bans is the ban list as the relay's ban file holds it.
func (f *fakeRelay) bans() *bans.List {
	f.lock.Lock()
	defer f.lock.Unlock()
	return bans.Parse(slices.Clone(f.banFile))
}

// holds reports whether the relay holds the event with the ID id.
func (f *fakeRelay) holds(id string) bool {
	f.lock.Lock()
	defer f.lock.Unlock()
	return slices.ContainsFunc(f.events, func(event nostr.Event) bool { return event.ID == id })
}

// hold puts event in the hold store, held for the case numbered n, as the case's hold leaves it: off the relay.
func (f *fakeRelay) hold(event nostr.Event, n cases.TicketNumber) {
	f.lock.Lock()
	defer f.lock.Unlock()
	f.held[event.ID] = heldEvent{event: event, ticket: n.String()}
}

// isHeld reports whether the hold store holds the event with the ID id.
func (f *fakeRelay) isHeld(id string) bool {
	f.lock.Lock()
	defer f.lock.Unlock()
	_, isHeld := f.held[id]
	return isHeld
}

// heldFor is the IDs of key's events the hold store holds for the case numbered n, in order.
func (f *fakeRelay) heldFor(n cases.TicketNumber, key string) []string {
	f.lock.Lock()
	defer f.lock.Unlock()
	var ids []string
	for id, held := range f.held {
		if held.ticket == n.String() && held.event.PubKey == key {
			ids = append(ids, id)
		}
	}
	slices.Sort(ids)
	return ids
}

// owned is the hashes of the blobs key owns on the blob server, in order.
func (f *fakeRelay) owned(key string) []string {
	f.lock.Lock()
	defer f.lock.Unlock()
	var hashes []string
	for hash, owners := range f.blobs {
		if slices.ContainsFunc(owners, func(u upload) bool { return u.key == key }) {
			hashes = append(hashes, hash)
		}
	}
	slices.Sort(hashes)
	return hashes
}

// plansRun is every plan the relay ran, in order.
func (f *fakeRelay) plansRun() []plans.Plan {
	f.lock.Lock()
	defer f.lock.Unlock()
	return slices.Clone(f.ran)
}

// fakeMaterial is the operator's sealed store, in memory: it keeps what it's given under references it numbers,
// and reads back only the kinds it can open, as the sealed store opens Online material and never Offline, noting
// each read and the case it's for, as the store's index does.
type fakeMaterial struct {
	lock    sync.Mutex
	kept    map[cases.SealedRef]material
	order   []cases.SealedRef
	offline map[string]bool
	reads   []read
	failing bool
}

// read is one read of the fake sealed store's: what it read, and for which case.
type read struct {
	ref   cases.SealedRef
	about cases.TicketNumber
}

// material is what the fake sealed store keeps under one reference.
type material struct {
	kind string
	data []byte
}

func newFakeMaterial() *fakeMaterial {
	return &fakeMaterial{kept: map[cases.SealedRef]material{},
		offline: map[string]bool{rights.RegistrationRecord: true}}
}

func (f *fakeMaterial) Keep(ctx context.Context, kind string, data []byte) (cases.SealedRef, error) {
	f.lock.Lock()
	defer f.lock.Unlock()
	if f.failing {
		return "", errors.New("fake material: the disk is full")
	}
	ref := cases.SealedRef("ref-" + strconv.Itoa(len(f.order)+1))
	f.kept[ref] = material{kind: kind, data: slices.Clone(data)}
	f.order = append(f.order, ref)
	return ref, nil
}

func (f *fakeMaterial) Read(ctx context.Context, ref cases.SealedRef, about cases.TicketNumber) ([]byte, bool,
	error) {
	f.lock.Lock()
	defer f.lock.Unlock()
	f.reads = append(f.reads, read{ref: ref, about: about})
	kept, found := f.kept[ref]
	switch {
	case !found:
		return nil, false, nil
	case f.offline[kept.kind]:
		return nil, false, errors.New("fake material: an object of the other class")
	}
	return slices.Clone(kept.data), true, nil
}

// keep keeps data as material of kind, as a program kept it before the test, and returns its reference.
func (f *fakeMaterial) keep(t *testing.T, kind, data string) cases.SealedRef {
	t.Helper()
	ref, err := f.Keep(context.Background(), kind, []byte(data))
	if err != nil {
		t.Fatal(err)
	}
	return ref
}

// spoil replaces what the store keeps under ref with bytes that aren't what was kept, as a fault would.
func (f *fakeMaterial) spoil(ref cases.SealedRef) {
	f.lock.Lock()
	defer f.lock.Unlock()
	kept := f.kept[ref]
	kept.data = []byte("not what was kept")
	f.kept[ref] = kept
}

// readsOf is every read of the store's, in order.
func (f *fakeMaterial) readsOf() []read {
	f.lock.Lock()
	defer f.lock.Unlock()
	return slices.Clone(f.reads)
}

// ofKind is everything the store keeps of kind, in the order it kept them.
func (f *fakeMaterial) ofKind(kind string) [][]byte {
	f.lock.Lock()
	defer f.lock.Unlock()
	var found [][]byte
	for _, ref := range f.order {
		if f.kept[ref].kind == kind {
			found = append(found, slices.Clone(f.kept[ref].data))
		}
	}
	return found
}

// fakeRegistrations is what a relay registered of each key: the devices from a map the test fills, the first date
// from the policy's first-seen rows on the fake relay, so a vanishing that forgets them leaves none, and the last
// from a map.
type fakeRegistrations struct {
	relay   *fakeRelay
	devices map[string][]string
	last    map[string]time.Time
}

func (f *fakeRegistrations) About(ctx context.Context, key string) (rights.Registration, error) {
	f.relay.lock.Lock()
	defer f.relay.lock.Unlock()
	return rights.Registration{Devices: f.devices[key], First: f.relay.firstSeen[key], Last: f.last[key]}, nil
}

// fakeLabels is the operator's labels, by the key each is about.
type fakeLabels map[string][]nostr.Event

func (f fakeLabels) About(ctx context.Context, key string) ([]nostr.Event, error) {
	return f[key], nil
}

// errHoldingsDown is the fake holdings' answer while the store behind it is down.
var errHoldingsDown = errors.New("the store behind the answer is down")

// fakeHoldings answers what a case a vanishing keeps holds from the fakes, as a program's adapter answers from the
// operator's stores: the events the fake relay's hold store holds for the case, the blobs the fake case store traces
// to it, and the blobs a key owns on the fake blob server. The method failing names, "Held", "Blobs" or "Owned",
// answers errHoldingsDown every time it's asked, as when the store behind it is down; the others answer as ever.
type fakeHoldings struct {
	relay   *fakeRelay
	cases   *fakeCases
	failing string
}

func (f *fakeHoldings) Held(ctx context.Context, c cases.Case, key string) ([]string, error) {
	if err := f.down("Held"); err != nil {
		return nil, err
	}
	return f.relay.heldFor(cases.TicketNumberOf(c.ID), key), nil
}

func (f *fakeHoldings) Blobs(ctx context.Context, c cases.Case) ([]string, error) {
	if err := f.down("Blobs"); err != nil {
		return nil, err
	}
	return f.cases.blobsOf(cases.TicketNumberOf(c.ID)), nil
}

func (f *fakeHoldings) Owned(ctx context.Context, key string) ([]string, error) {
	if err := f.down("Owned"); err != nil {
		return nil, err
	}
	return f.relay.owned(key), nil
}

// down is errHoldingsDown, naming method, while failing names it; nil otherwise.
func (f *fakeHoldings) down(method string) error {
	if f.failing != method {
		return nil
	}
	return fmt.Errorf("fake holdings: %s: %w", method, errHoldingsDown)
}

// world is a relay, its operator's stores and mailbox, and the Rights over them, on a clock a test moves.
type world struct {
	clock         *testkit.ManualClock
	cases         *fakeCases
	relay         *fakeRelay
	material      *fakeMaterial
	registrations *fakeRegistrations
	labels        fakeLabels
	holdings      *fakeHoldings
	operator      *contracttest.Mailbox
	rights        *rights.Rights
}

// newWorld is a world whose clock shows start, with nothing in it.
func newWorld(t *testing.T, start time.Time) *world {
	t.Helper()
	table, err := rights.Clocks(nil)
	if err != nil {
		t.Fatalf("Clocks: %v", err)
	}
	w := &world{clock: testkit.NewManualClock(start), labels: fakeLabels{},
		operator: testMailbox("operator"), material: newFakeMaterial()}
	w.cases = newFakeCases(table, w.clock.Now)
	w.relay = newFakeRelay(w.clock.Now, w.cases)
	w.registrations = &fakeRegistrations{relay: w.relay, devices: map[string][]string{}, last: map[string]time.Time{}}
	w.holdings = &fakeHoldings{relay: w.relay, cases: w.cases}
	w.rights, err = rights.New(w.options())
	if err != nil {
		t.Fatalf("New: %v", err)
	}
	return w
}

// options are the options a world's Rights is made with.
func (w *world) options() rights.Options {
	return rights.Options{
		Instance: plans.Instance{Relays: []string{thisRelay}, Modules: []plans.Module{plans.ModulePolicy,
			plans.ModuleSearch, plans.ModuleBlob, plans.ModuleCache, plans.ModulePush}},
		Cases: w.cases, Executor: w.relay, Material: w.material, Registrations: w.registrations,
		Labels: w.labels, Holdings: w.holdings, Bans: w.relay.bans, Mailbox: w.operator, Now: w.clock.Now,
	}
}

// testMailbox is the mailbox of the key seed works out, recording no calls, on a clock fixed at openedAt, as every
// mailbox these tests make is. Rights only seals with one, which dates nothing, in parts of NIP-44's usual 65,535
// bytes at most, the most wrap's default seals.
func testMailbox(seed string) *contracttest.Mailbox {
	return contracttest.NewMailbox(seed, nil, openedAt, wrap.Options{})
}

// signed is event signed by the key seed works out.
func signed(t *testing.T, seed string, event nostr.Event) nostr.Event {
	t.Helper()
	signedEvent, err := nostrtest.NewSigner(seed).Sign(context.Background(), event)
	if err != nil {
		t.Fatal(err)
	}
	return signedEvent
}

// keyOf is the public key seed works out.
func keyOf(seed string) string {
	return nostrtest.NewSigner(seed).PublicKey()
}
