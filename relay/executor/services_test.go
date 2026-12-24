package executor_test

import (
	"context"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"reflect"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/banfile"
	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/contract/contracttest"
	"github.com/noidme-git/NamusKit/relay/control"
	"github.com/noidme-git/NamusKit/relay/executor"
	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// services are the fakes behind a test's targets, those of contract's seams recording into one Calls: search's and
// the blob server's, each behind a control socket of its own, as an instance runs them, and the cache's in front of
// the blob server; with a fake of the blob server's record of who owns each blob, and the ban file a writer appends
// to.
type services struct {
	calls   contracttest.Calls
	search  contracttest.Evicter
	blobs   contracttest.BlobRemover
	cache   contracttest.CachePurger
	owners  owners
	banFile string
}

// newServices makes the fakes, and a ban file's path in a folder of the test's.
func newServices(t *testing.T) *services {
	t.Helper()
	s := &services{banFile: filepath.Join(t.TempDir(), "bans")}
	s.search.Calls, s.blobs.Calls, s.cache.Calls = &s.calls, &s.calls, &s.calls
	return s
}

// targets are the services as an executor's targets, with relay as the relay's store, store as the case journal and
// steps running the other kinds: search and the blob server through clients of their sockets, which serve until the
// test ends.
func (s *services) targets(t *testing.T, relay executor.Relay, store *casejournal.Store,
	steps executor.Runner) executor.Targets {
	t.Helper()
	return executor.Targets{Relay: relay, Cases: store, Bans: banfile.NewWriter(s.banFile, nil),
		Blobs: serveControl(t, "blob.sock", control.Mux{BlobRemover: &s.blobs}), Owners: &s.owners,
		Cache: &s.cache, Search: serveControl(t, "search.sock", control.Mux{Evicter: &s.search}),
		Runners: runners(steps)}
}

// serveControl serves mux on a control socket named name until the test ends, and returns a client of it. The
// socket is in a folder of its own whose path is short, since a socket's path must fit in about a hundred bytes,
// which a test's own temporary folder may not leave room for.
func serveControl(t *testing.T, name string, mux control.Mux) *control.Client {
	t.Helper()
	dir, err := os.MkdirTemp("", "executor")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = os.RemoveAll(dir) })
	path := filepath.Join(dir, name)
	server, err := control.Listen(path, mux, control.Options{})
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	served := make(chan error, 1)
	go func() { served <- server.Serve(ctx) }()
	t.Cleanup(func() {
		cancel()
		if err := <-served; err != nil {
			t.Errorf("serve: %v", err)
		}
	})
	return control.NewClient(path)
}

// owners is a fake executor.BlobOwners: it records each key it's asked to disown, with its until.
type owners struct {
	lock     sync.Mutex
	disowned []disowned
}

// disowned is one call to Disown.
type disowned struct {
	key   string
	until time.Time
}

// Disown records the call, then returns ctx's error when ctx has ended.
func (o *owners) Disown(ctx context.Context, key string, until time.Time) error {
	o.lock.Lock()
	defer o.lock.Unlock()
	o.disowned = append(o.disowned, disowned{key: key, until: until})
	return ctx.Err()
}

// calls are the calls Disown took, in order.
func (o *owners) calls() []disowned {
	o.lock.Lock()
	defer o.lock.Unlock()
	return slices.Clone(o.disowned)
}

// banEntries are the entries of the ban file at path, in order. The test fails on a file the list finds problems in.
func banEntries(t *testing.T, path string) []bans.Entry {
	t.Helper()
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	list := bans.Parse(data)
	if problems := list.Problems(); len(problems) > 0 {
		t.Fatalf("the ban file has problems: %v", problems)
	}
	return list.Entries()
}

// sameEntry reports whether two ban entries are the same decision, at the same times.
func sameEntry(a, b bans.Entry) bool {
	return a.Subject == b.Subject && a.Value == b.Value && a.Lift == b.Lift && a.Why == b.Why &&
		a.Ticket == b.Ticket && a.At.Equal(b.At) && a.Until.Equal(b.Until)
}

func TestATakedownReachesEveryServiceItActsOn(t *testing.T) {
	clock := testkit.NewManualClock(start)
	store := caseStore(t, clock)
	takedown := report("takedown-1")
	number := acknowledged(t, store, takedown)
	address := "30402:" + authorA + ":bike-42"
	link := "https://media.example/" + blobB
	plan, err := plans.Takedown{Case: takedown, Author: authorA, Address: address,
		Photos: []plans.Photo{{Hash: blobB, URLs: []string{link}}}}.Plan(plans.Instance{
		Modules: []plans.Module{plans.ModuleSearch, plans.ModuleBlob, plans.ModuleCache}})
	if err != nil {
		t.Fatalf("Plan: %v", err)
	}
	s := newServices(t)
	relay, folder := newFakeStrfry(t, executor.StrfryOptions{})
	steps := &runner{}
	e := open(t, t.TempDir(), clock, executor.Options{Targets: s.targets(t, relay, store, steps)})
	if err := e.Run(context.Background(), plan); err != nil {
		t.Fatalf("Run: %v", err)
	}
	banned := func(subject bans.Subject, value string) bans.Entry {
		return bans.Entry{Subject: subject, Value: value, Why: reason, Ticket: plan.Ticket, At: start}
	}
	wantBans := []bans.Entry{banned(bans.Event, eventX), banned(bans.Address, address), banned(bans.Hash, blobB)}
	if got := banEntries(t, s.banFile); !slices.EqualFunc(got, wantBans, sameEntry) {
		t.Errorf("the ban file holds\n%+v, want\n%+v", got, wantBans)
	}
	wantDeleted := [][]string{
		{strfryConfig, "delete", `--filter={"ids":["` + eventX + `"]}`},
		{strfryConfig, "delete", `--filter={"authors":["` + authorA + `"],"kinds":[30402],"#d":["bike-42"]}`},
	}
	if got := argsOf(strfryCalls(t, folder)); !slices.EqualFunc(got, wantDeleted, slices.Equal) {
		t.Errorf("strfry ran with\n%q, want\n%q", got, wantDeleted)
	}
	if got := s.blobs.Deleted(); !slices.Equal(got, []string{blobB}) {
		t.Errorf("the blob server deleted %q, want the photo's hash", got)
	}
	if got := s.cache.Purged(); !slices.EqualFunc(got, [][]string{{link}}, slices.Equal) {
		t.Errorf("the cache purged %q, want the photo's link", got)
	}
	wantEvicted := []contract.Eviction{{IDs: []string{eventX}, Addresses: []string{address}, Hashes: []string{blobB}}}
	if got := s.search.Evicted(); !reflect.DeepEqual(got, wantEvicted) {
		t.Errorf("search evicted %+v, want %+v", got, wantEvicted)
	}
	wantCalls := []contracttest.Call{{Fake: "blob-remover", Method: "DeleteBlob"}, {Fake: "purger", Method: "Purge"},
		{Fake: "evicter", Method: "Evict"}}
	if got := s.calls.List(); !slices.Equal(got, wantCalls) {
		t.Errorf("the services took %v, want %v", got, wantCalls)
	}
	wantRun := []plans.Kind{plans.KindSeal, plans.KindNotifyAuthor, plans.KindNotifyReporter}
	if got := steps.kinds(); !equalKinds(got, wantRun) {
		t.Errorf("the runners ran %v, want %v", got, wantRun)
	}
	if got := states(t, store, number); !slices.Equal(got, decidedTrail) {
		t.Errorf("the case passed through %v, want %v", got, decidedTrail)
	}
}

func TestAVanishingEndsTheKeysOwnershipOfItsBlobsAndEvictsIt(t *testing.T) {
	clock := testkit.NewManualClock(start)
	vanished := time.Unix(1764579600, 0).UTC()
	plan := plans.Plan{Ticket: ticketOf("vanish-1"), Why: "rights.vanish", Steps: []plans.Step{
		{Kind: plans.KindDeny, Bans: []plans.Ban{{Type: bans.Vanished, Value: authorA, At: vanished.Add(time.Second)}}},
		{Kind: plans.KindDeleteBlobs, Keys: []string{authorA}, Until: vanished},
		{Kind: plans.KindEvict, Keys: []string{authorA}},
	}}
	s := newServices(t)
	e := open(t, t.TempDir(), clock, executor.Options{Targets: s.targets(t, nil, nil, &runner{})})
	if err := e.Run(context.Background(), plan); err != nil {
		t.Fatalf("Run: %v", err)
	}
	wantBans := []bans.Entry{{Subject: bans.Vanished, Value: authorA, Why: "rights.vanish", Ticket: plan.Ticket,
		At: vanished.Add(time.Second)}}
	if got := banEntries(t, s.banFile); !slices.EqualFunc(got, wantBans, sameEntry) {
		t.Errorf("the ban file holds\n%+v, want\n%+v, dated when the key vanished", got, wantBans)
	}
	if got, want := s.owners.calls(), []disowned{{key: authorA, until: vanished}}; !slices.EqualFunc(got, want,
		func(a, b disowned) bool { return a.key == b.key && a.until.Equal(b.until) }) {
		t.Errorf("the blob server's owners were asked to disown %+v, want %+v", got, want)
	}
	if got := s.blobs.Deleted(); len(got) > 0 {
		t.Errorf("the blob server deleted %q, want none by hash", got)
	}
	if got, want := s.search.Evicted(), []contract.Eviction{{Keys: []string{authorA}}}; !reflect.DeepEqual(got, want) {
		t.Errorf("search evicted %+v, want %+v", got, want)
	}
}

func TestAnUndenyLiftsEachBanItNames(t *testing.T) {
	clock := testkit.NewManualClock(start)
	s := newServices(t)
	held := bans.Entry{Subject: bans.Held, Value: eventX, Why: reason, Ticket: ticketOf("report-1"),
		At: start.Add(-time.Hour)}
	if err := banfile.NewWriter(s.banFile, nil).Append(held); err != nil {
		t.Fatal(err)
	}
	plan := plans.Plan{Ticket: ticketOf("report-1"), Why: reason, Steps: []plans.Step{
		{Kind: plans.KindUndeny, Bans: []plans.Ban{{Type: bans.Held, Value: eventX}}},
	}}
	e := open(t, t.TempDir(), clock, executor.Options{Targets: s.targets(t, nil, nil, &runner{})})
	if err := e.Run(context.Background(), plan); err != nil {
		t.Fatalf("Run: %v", err)
	}
	lifted := bans.Entry{Subject: bans.Held, Value: eventX, Lift: true, Why: reason, Ticket: plan.Ticket, At: start}
	if got, want := banEntries(t, s.banFile), []bans.Entry{held, lifted}; !slices.EqualFunc(got, want, sameEntry) {
		t.Errorf("the ban file holds\n%+v, want\n%+v", got, want)
	}
	data, err := os.ReadFile(s.banFile)
	if err != nil {
		t.Fatal(err)
	}
	if _, stillHeld := bans.Parse(data).Match(bans.Held, eventX, start); stillHeld {
		t.Error("the event is still held once its hold was lifted")
	}
}

func TestAnEvictionTooLongForAControlLineGoesInParts(t *testing.T) {
	clock := testkit.NewManualClock(start)
	ids := make([]string, control.MaxLineBytes/64)
	for index := range ids {
		ids[index] = fmt.Sprintf("%064x", index)
	}
	plan := plans.Plan{Ticket: ticketOf("report-1"), Why: reason, Steps: []plans.Step{
		{Kind: plans.KindEvict, Events: ids},
	}}
	s := newServices(t)
	e := open(t, t.TempDir(), clock, executor.Options{Targets: s.targets(t, nil, nil, &runner{})})
	if err := e.Run(context.Background(), plan); err != nil {
		t.Fatalf("Run: %v", err)
	}
	evicted := s.search.Evicted()
	var got []string
	for _, eviction := range evicted {
		got = append(got, eviction.IDs...)
	}
	if len(evicted) < 2 || !slices.Equal(got, ids) {
		t.Errorf("search took %d evictions of %d IDs in all, want the %d IDs in order, in two or more parts",
			len(evicted), len(got), len(ids))
	}
}

func TestAStepNeedsTheTargetItActsOn(t *testing.T) {
	relay, _ := newFakeStrfry(t, executor.StrfryOptions{})
	full := func() executor.Targets {
		return executor.Targets{Relay: relay, Bans: banfile.NewWriter(filepath.Join(t.TempDir(), "bans"), nil),
			Blobs: &contracttest.BlobRemover{}, Owners: &owners{}, Cache: &contracttest.CachePurger{},
			Search: &contracttest.Evicter{}}
	}
	cases := []struct {
		name    string
		step    plans.Step
		without func(targets *executor.Targets)
	}{
		{"a deny with no ban list", plans.Step{Kind: plans.KindDeny, Bans: []plans.Ban{{Type: bans.Event,
			Value: eventX}}}, func(targets *executor.Targets) { targets.Bans = nil }},
		{"an undeny with no ban list", plans.Step{Kind: plans.KindUndeny, Bans: []plans.Ban{{Type: bans.Event,
			Value: eventX}}}, func(targets *executor.Targets) { targets.Bans = nil }},
		{"a delete-events with no relay", plans.Step{Kind: plans.KindDeleteEvents, Events: []string{eventX}},
			func(targets *executor.Targets) { targets.Relay = nil }},
		{"a delete-blobs of a blob with no blob server", plans.Step{Kind: plans.KindDeleteBlobs,
			Blobs: []string{blobB}}, func(targets *executor.Targets) { targets.Blobs = nil }},
		{"a delete-blobs of a key's with no record of owners", plans.Step{Kind: plans.KindDeleteBlobs,
			Keys: []string{authorA}}, func(targets *executor.Targets) { targets.Owners = nil }},
		{"a purge-cache with no cache", plans.Step{Kind: plans.KindPurgeCache,
			URLs: []string{"https://media.example/" + blobB}}, func(targets *executor.Targets) { targets.Cache = nil }},
		{"an evict with no search", plans.Step{Kind: plans.KindEvict, Events: []string{eventX}},
			func(targets *executor.Targets) { targets.Search = nil }},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			targets := full()
			c.without(&targets)
			e := open(t, t.TempDir(), testkit.NewManualClock(start), executor.Options{Targets: targets})
			plan := plans.Plan{Ticket: ticketOf("report-1"), Why: reason, Steps: []plans.Step{c.step}}
			err := e.Run(context.Background(), plan)
			if !errors.Is(err, executor.ErrNoTarget) || !strings.Contains(err.Error(), string(c.step.Kind)) {
				t.Errorf("Run: %v, want ErrNoTarget naming %s", err, c.step.Kind)
			}
		})
	}
}
