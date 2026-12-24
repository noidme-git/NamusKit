package executor_test

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"maps"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/banfile"
	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/executor"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// heldX and heldY are eventX and eventY as their author sent them, which the hold store keeps: JSON spaced and
// escaped as a client wrote it, which an import gives the relay byte for byte, never written again. Their signatures
// are made up: the fakes don't check them.
var (
	heldX = []byte(`{"id":"` + eventX + `", "pubkey":"` + authorA + `","created_at":1764579600,"kind":1,` +
		`"tags":[["t","bike"]],"content":"café \"bike\" \/ 42","sig":"` + strings.Repeat("c", 128) + `"}`)
	heldY = []byte(`{ "kind": 1, "id": "` + eventY + `", "pubkey": "` + authorA + `", "created_at": 1764579601,` +
		` "tags": [], "content": "🚲", "sig": "` + strings.Repeat("d", 128) + `" }`)
)

// trail records the calls a test's hold store and relay take, in order, each as "method id".
type trail struct {
	lock  sync.Mutex
	calls []string
}

func (t *trail) add(method, id string) {
	t.lock.Lock()
	defer t.lock.Unlock()
	t.calls = append(t.calls, method+" "+id)
}

func (t *trail) list() []string {
	t.lock.Lock()
	defer t.lock.Unlock()
	return slices.Clone(t.calls)
}

// errNotHeld is the fake hold store's answer for an ID it holds no event by. Trying again can't mend it, as when the
// event lapsed at its expiry, so the store's Approve wraps it in executor.ErrFinal, as HoldStore says.
var errNotHeld = errors.New("no event held by that ID")

// holdStore is a fake executor.HoldStore: it keeps events by ID, records each call on its trail, and calls
// onApprove, when it's set, as it approves an event.
type holdStore struct {
	trail     *trail
	onApprove func(id string)

	lock sync.Mutex
	held map[string][]byte
	why  map[string]string
}

// newHoldStore makes a hold store that holds held, recording on calls.
func newHoldStore(calls *trail, held map[string][]byte) *holdStore {
	h := &holdStore{trail: calls, held: map[string][]byte{}, why: map[string]string{}}
	for id, raw := range held {
		h.held[id] = bytes.Clone(raw)
	}
	return h
}

func (h *holdStore) Hold(ctx context.Context, id string, raw []byte, why string) error {
	h.trail.add("hold", id)
	if err := ctx.Err(); err != nil {
		return err
	}
	h.lock.Lock()
	defer h.lock.Unlock()
	if _, found := h.held[id]; !found {
		h.held[id], h.why[id] = bytes.Clone(raw), why
	}
	return nil
}

func (h *holdStore) Approve(ctx context.Context, id string) ([]byte, error) {
	h.trail.add("approve", id)
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	if h.onApprove != nil {
		h.onApprove(id)
	}
	h.lock.Lock()
	defer h.lock.Unlock()
	raw, found := h.held[id]
	if !found {
		return nil, fmt.Errorf("%w: %w", executor.ErrFinal, errNotHeld)
	}
	return bytes.Clone(raw), nil
}

func (h *holdStore) Release(ctx context.Context, id string) error {
	h.trail.add("release", id)
	if err := ctx.Err(); err != nil {
		return err
	}
	h.lock.Lock()
	defer h.lock.Unlock()
	delete(h.held, id)
	return nil
}

// holding returns the events the store holds, by ID.
func (h *holdStore) holding() map[string][]byte {
	h.lock.Lock()
	defer h.lock.Unlock()
	return maps.Clone(h.held)
}

// memoryRelay is a fake of the relay's own store, as executor.Relay changes it and executor.Reader reads it: it
// keeps events by ID, records each import and each deletion on its trail, and drops the first drops imports it's
// given, as a relay that refuses an event without saying so. It deletes by ID alone, as the tests' plans do.
type memoryRelay struct {
	trail *trail

	lock     sync.Mutex
	drops    int
	events   map[string][]byte
	imported [][]byte
}

// newMemoryRelay makes a relay that holds events, recording on calls.
func newMemoryRelay(calls *trail, events map[string][]byte) *memoryRelay {
	r := &memoryRelay{trail: calls, events: map[string][]byte{}}
	for id, raw := range events {
		r.events[id] = bytes.Clone(raw)
	}
	return r
}

func (r *memoryRelay) Delete(ctx context.Context, filter nostr.Filter) error {
	if len(filter.Authors)+len(filter.Kinds)+len(filter.Tags) > 0 || filter.Until != nil || len(filter.IDs) == 0 {
		return errors.New("the fake relay deletes by ID alone")
	}
	for _, id := range filter.IDs {
		r.trail.add("delete", id)
	}
	if err := ctx.Err(); err != nil {
		return err
	}
	r.lock.Lock()
	defer r.lock.Unlock()
	for _, id := range filter.IDs {
		delete(r.events, id)
	}
	return nil
}

func (r *memoryRelay) Import(ctx context.Context, raw []byte) error {
	var event struct {
		ID string `json:"id"`
	}
	if err := json.Unmarshal(raw, &event); err != nil {
		return err
	}
	r.trail.add("import", event.ID)
	if err := ctx.Err(); err != nil {
		return err
	}
	r.lock.Lock()
	defer r.lock.Unlock()
	r.imported = append(r.imported, bytes.Clone(raw))
	if r.drops > 0 {
		r.drops--
		return nil
	}
	r.events[event.ID] = bytes.Clone(raw)
	return nil
}

func (r *memoryRelay) Read(ctx context.Context, ids []string) (map[string][]byte, error) {
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	r.lock.Lock()
	defer r.lock.Unlock()
	found := map[string][]byte{}
	for _, id := range ids {
		if raw, holds := r.events[id]; holds {
			found[id] = bytes.Clone(raw)
		}
	}
	return found, nil
}

// importedBytes are the bytes each import was given, in order.
func (r *memoryRelay) importedBytes() [][]byte {
	r.lock.Lock()
	defer r.lock.Unlock()
	return slices.Clone(r.imported)
}

// holding returns the events the relay holds, by ID.
func (r *memoryRelay) holding() map[string][]byte {
	r.lock.Lock()
	defer r.lock.Unlock()
	return maps.Clone(r.events)
}

// policy is an instance that runs a write policy, which keeps the hold store, and nothing else beside its relay.
var policy = plans.Instance{Modules: []plans.Module{plans.ModulePolicy}}

func TestAnApprovalImportsTheHeldBytesAsTheyAre(t *testing.T) {
	clock := testkit.NewManualClock(start)
	store := caseStore(t, clock)
	approval := report("held-1")
	number := acknowledged(t, store, approval)
	banFile := filepath.Join(t.TempDir(), "bans")
	writer := banfile.NewWriter(banFile, nil)
	heldBan := func(id string) bans.Entry {
		return bans.Entry{Subject: bans.Held, Value: id, Why: reason, Ticket: ticketOf("held-1"),
			At: start.Add(-time.Hour)}
	}
	if err := writer.Append(heldBan(eventX), heldBan(eventY)); err != nil {
		t.Fatal(err)
	}
	var calls trail
	holds := newHoldStore(&calls, map[string][]byte{eventX: heldX, eventY: heldY})
	holds.onApprove = func(id string) {
		data, err := os.ReadFile(banFile)
		if err != nil {
			t.Error(err)
			return
		}
		if _, stillHeld := bans.Parse(data).Match(bans.Held, id, start); stillHeld {
			t.Errorf("the hold store approved %s while its held ban was in force", id)
		}
	}
	relay := newMemoryRelay(&calls, nil)
	plan, err := plans.Approval{Case: approval, Events: []string{eventX, eventY}, Author: authorA}.Plan(policy)
	if err != nil {
		t.Fatalf("Plan: %v", err)
	}
	steps := &runner{}
	e := open(t, t.TempDir(), clock, executor.Options{Targets: executor.Targets{Relay: relay, Reader: relay,
		Holds: holds, Bans: writer, Cases: store, Runners: runners(steps)}})
	if err := e.Run(context.Background(), plan); err != nil {
		t.Fatalf("Run: %v", err)
	}
	if got, want := relay.importedBytes(), [][]byte{heldX, heldY}; !slices.EqualFunc(got, want, bytes.Equal) {
		t.Errorf("the relay was given\n%s\nwant the held bytes\n%s", bytes.Join(got, []byte("\n")),
			bytes.Join(want, []byte("\n")))
	}
	want := []string{"approve " + eventX, "import " + eventX, "approve " + eventY, "import " + eventY,
		"release " + eventX, "release " + eventY}
	if got := calls.list(); !slices.Equal(got, want) {
		t.Errorf("the hold store and the relay took\n%q, want\n%q", got, want)
	}
	if held := holds.holding(); len(held) > 0 {
		t.Errorf("the hold store still holds %d events once they were approved", len(held))
	}
	if got, want := steps.kinds(), []plans.Kind{plans.KindNotifyAuthor, plans.KindNotifyReporter}; !equalKinds(got,
		want) {
		t.Errorf("the runners ran %v, want %v", got, want)
	}
	if got := states(t, store, number); !slices.Equal(got, decidedTrail) {
		t.Errorf("the case passed through %v, want %v", got, decidedTrail)
	}
}

func TestAnImportTheRelayDidntKeepIsTriedAgainBeforeAnythingIsReleased(t *testing.T) {
	clock := newWatchedClock()
	var calls trail
	holds := newHoldStore(&calls, map[string][]byte{eventX: heldX})
	relay := newMemoryRelay(&calls, nil)
	relay.drops = 1
	plan := plans.Plan{Ticket: ticketOf("held-1"), Why: reason, Steps: []plans.Step{
		{Kind: plans.KindImport, Events: []string{eventX}},
		{Kind: plans.KindRelease, Events: []string{eventX}},
	}}
	var log lines
	e := open(t, t.TempDir(), clock.ManualClock, executor.Options{After: clock.After, Log: log.log,
		Targets: executor.Targets{Relay: relay, Reader: relay, Holds: holds}})
	ran := make(chan error, 1)
	go func() { ran <- e.Run(context.Background(), plan) }()
	clock.expectWait(t, ran, time.Second)
	if err := <-ran; err != nil {
		t.Fatalf("Run: %v", err)
	}
	want := []string{"approve " + eventX, "import " + eventX, "approve " + eventX, "import " + eventX,
		"release " + eventX}
	if got := calls.list(); !slices.Equal(got, want) {
		t.Errorf("the hold store and the relay took\n%q, want\n%q", got, want)
	}
	if got := relay.holding()[eventX]; !bytes.Equal(got, heldX) {
		t.Errorf("the relay holds %s, want the held bytes", got)
	}
	logged := log.all()
	if len(logged) != 1 || !strings.Contains(logged[0], "step 1 of 2 (import)") {
		t.Fatalf("logged %q, want one line for the import that failed", logged)
	}
	for _, private := range []string{eventX, authorA, "bike", reason, plan.Ticket} {
		if strings.Contains(logged[0], private) {
			t.Errorf("the log line %q gives what the plan names", logged[0])
		}
	}
}

func TestAnEventTheRelayHoldsAlreadyIsntImportedAgain(t *testing.T) {
	clock := testkit.NewManualClock(start)
	var calls trail
	// eventX was imported before the executor stopped, its record lost; once the relay took it, the hold store let
	// it go.
	holds := newHoldStore(&calls, map[string][]byte{eventY: heldY})
	relay := newMemoryRelay(&calls, map[string][]byte{eventX: heldX})
	plan := plans.Plan{Ticket: ticketOf("held-1"), Why: reason, Steps: []plans.Step{
		{Kind: plans.KindImport, Events: []string{eventX, eventY}},
		{Kind: plans.KindRelease, Events: []string{eventX, eventY}},
	}}
	e := open(t, t.TempDir(), clock, executor.Options{Targets: executor.Targets{Relay: relay, Reader: relay,
		Holds: holds}})
	if err := e.Run(context.Background(), plan); err != nil {
		t.Fatalf("Run: %v", err)
	}
	want := []string{"approve " + eventY, "import " + eventY, "release " + eventX, "release " + eventY}
	if got := calls.list(); !slices.Equal(got, want) {
		t.Errorf("the hold store and the relay took\n%q, want\n%q", got, want)
	}
}

func TestAHoldCopiesTheRelaysBytesIntoTheHoldStore(t *testing.T) {
	clock := testkit.NewManualClock(start)
	store := caseStore(t, clock)
	held := report("hold-1")
	number := acknowledged(t, store, held)
	banFile := filepath.Join(t.TempDir(), "bans")
	var calls trail
	holds := newHoldStore(&calls, nil)
	// eventY isn't in the relay, as when its author deleted it: there's nothing of it to hold.
	relay := newMemoryRelay(&calls, map[string][]byte{eventX: heldX})
	plan, err := plans.Hold{Case: held, Events: []string{eventX, eventY}}.Plan(policy)
	if err != nil {
		t.Fatalf("Plan: %v", err)
	}
	e := open(t, t.TempDir(), clock, executor.Options{Targets: executor.Targets{Relay: relay, Reader: relay,
		Holds: holds, Bans: banfile.NewWriter(banFile, nil), Cases: store}})
	if err := e.Run(context.Background(), plan); err != nil {
		t.Fatalf("Run: %v", err)
	}
	want := []string{"hold " + eventX, "delete " + eventX, "delete " + eventY}
	if got := calls.list(); !slices.Equal(got, want) {
		t.Errorf("the hold store and the relay took\n%q, want\n%q", got, want)
	}
	if got := holds.holding(); len(got) != 1 || !bytes.Equal(got[eventX], heldX) {
		t.Errorf("the hold store holds %q, want eventX's bytes alone", got)
	}
	if got := holds.why[eventX]; got != reason {
		t.Errorf("eventX is held for %q, want the plan's reason", got)
	}
	if got := relay.holding(); len(got) > 0 {
		t.Errorf("the relay still holds %d events once they were held", len(got))
	}
	heldBan := func(id string) bans.Entry {
		return bans.Entry{Subject: bans.Held, Value: id, Why: reason, Ticket: plan.Ticket, At: start}
	}
	if got, want := banEntries(t, banFile), []bans.Entry{heldBan(eventX), heldBan(eventY)}; !slices.EqualFunc(got,
		want, sameEntry) {
		t.Errorf("the ban file holds\n%+v, want\n%+v", got, want)
	}
	wantTrail := []cases.State{cases.Received, cases.Acknowledged, cases.Held}
	if got := states(t, store, number); !slices.Equal(got, wantTrail) {
		t.Errorf("the case passed through %v, want %v", got, wantTrail)
	}
}

func TestAHeldEventsStepNeedsTheHoldStoreAndTheRelay(t *testing.T) {
	var calls trail
	full := func() executor.Targets {
		relay := newMemoryRelay(&calls, nil)
		return executor.Targets{Relay: relay, Reader: relay, Holds: newHoldStore(&calls, nil)}
	}
	events := []string{eventX}
	tests := []struct {
		name    string
		step    plans.Step
		without func(targets *executor.Targets)
	}{
		{"a hold with no hold store", plans.Step{Kind: plans.KindHold, Events: events},
			func(targets *executor.Targets) { targets.Holds = nil }},
		{"a hold with no reader", plans.Step{Kind: plans.KindHold, Events: events},
			func(targets *executor.Targets) { targets.Reader = nil }},
		{"an import with no hold store", plans.Step{Kind: plans.KindImport, Events: events},
			func(targets *executor.Targets) { targets.Holds = nil }},
		{"an import with no relay", plans.Step{Kind: plans.KindImport, Events: events},
			func(targets *executor.Targets) { targets.Relay = nil }},
		{"an import with no reader", plans.Step{Kind: plans.KindImport, Events: events},
			func(targets *executor.Targets) { targets.Reader = nil }},
		{"a release with no hold store", plans.Step{Kind: plans.KindRelease, Events: events},
			func(targets *executor.Targets) { targets.Holds = nil }},
	}
	for _, c := range tests {
		t.Run(c.name, func(t *testing.T) {
			targets := full()
			c.without(&targets)
			e := open(t, t.TempDir(), testkit.NewManualClock(start), executor.Options{Targets: targets})
			plan := plans.Plan{Ticket: ticketOf("held-1"), Why: reason, Steps: []plans.Step{c.step}}
			err := e.Run(context.Background(), plan)
			if !errors.Is(err, executor.ErrNoTarget) || !strings.Contains(err.Error(), string(c.step.Kind)) {
				t.Errorf("Run: %v, want ErrNoTarget naming %s", err, c.step.Kind)
			}
		})
	}
	if got := calls.list(); len(got) > 0 {
		t.Errorf("a refused plan reached its targets: %q", got)
	}
}
