package main

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"iter"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/banfile"
	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/control"
	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/follow/followtest"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/reload"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// rawRelay is a fake relay (followtest.Source) that gives each event's JSON beside it, as a follow.RawSource does:
// the bytes a test stored it as, or else as MarshalJSON writes it. A cap above zero holds each stored read to that many
// events, whatever limit it asks for, as a relay caps the limit a read may ask for.
type rawRelay struct {
	*followtest.Source
	cap  int64
	lock *sync.Mutex
	json map[string][]byte // each event's bytes, by its ID
}

// newRawRelay is a rawRelay that holds no events, holding each stored read to cap events when it's above zero.
func newRawRelay(cap int64) rawRelay {
	return rawRelay{Source: followtest.NewSource(), cap: cap, lock: &sync.Mutex{}, json: map[string][]byte{}}
}

// Events reads as the relay does, a stored read held to its cap.
func (r rawRelay) Events(ctx context.Context, f nostr.Filter, live bool) (iter.Seq2[nostr.Event, error], error) {
	if !live && r.cap > 0 && (f.Limit == nil || *f.Limit > r.cap) {
		f.Limit = &r.cap
	}
	return r.Source.Events(ctx, f, live)
}

// RawEvents reads as Events does, and gives each event's bytes.
func (r rawRelay) RawEvents(ctx context.Context, f nostr.Filter, live bool) (iter.Seq2[follow.Raw, error], error) {
	events, err := r.Events(ctx, f, live)
	if err != nil {
		return nil, err
	}
	return func(yield func(follow.Raw, error) bool) {
		for e, err := range events {
			raw := follow.Raw{Event: e}
			if err == nil {
				raw.JSON = r.bytesOf(e)
			}
			if !yield(raw, err) {
				return
			}
		}
	}, nil
}

// bytesOf is the bytes e was stored as, or else e as MarshalJSON writes it.
func (r rawRelay) bytesOf(e nostr.Event) []byte {
	r.lock.Lock()
	kept, found := r.json[e.ID]
	r.lock.Unlock()
	if found {
		return kept
	}
	written, _ := e.MarshalJSON()
	return written
}

// keep reads data as an event, keeps its bytes, and gives the event, failing the test when nostr can't read it.
func (r rawRelay) keep(t *testing.T, data []byte) nostr.Event {
	t.Helper()
	e := rawOf(t, data).Event
	r.lock.Lock()
	defer r.lock.Unlock()
	r.json[e.ID] = data
	return e
}

// storeJSON stores the events whose bytes are data, as Store does.
func (r rawRelay) storeJSON(t *testing.T, data ...[]byte) {
	t.Helper()
	for _, one := range data {
		r.Store(r.keep(t, one))
	}
}

// publishJSON has the events whose bytes are data arrive, as Publish does.
func (r rawRelay) publishJSON(t *testing.T, data ...[]byte) {
	t.Helper()
	for _, one := range data {
		r.Publish(r.keep(t, one))
	}
}

// tally keeps what a test's relay counts, and tells the test of each count.
type tally struct {
	lock   sync.Mutex
	counts map[string]int
	added  chan struct{} // holds a signal once a count was added since the test last looked
}

// newTally is a tally that has counted nothing.
func newTally() *tally {
	return &tally{counts: map[string]int{}, added: make(chan struct{}, 1)}
}

// add counts n under name, and panics on a name counterNames doesn't give, as package counts does.
func (c *tally) add(name string, n int) {
	if !slices.Contains(counterNames(), name) {
		panic("a count the relay doesn't name: " + name)
	}
	c.lock.Lock()
	c.counts[name] += n
	c.lock.Unlock()
	select {
	case c.added <- struct{}{}:
	default:
	}
}

// count is what name counts so far.
func (c *tally) count(name string) int {
	c.lock.Lock()
	defer c.lock.Unlock()
	return c.counts[name]
}

// waitFor waits until name counts at least n, failing the test when it doesn't within patience.
func (c *tally) waitFor(t *testing.T, name string, n int) {
	t.Helper()
	timeout := time.After(patience)
	for c.count(name) < n {
		select {
		case <-c.added:
		case <-timeout:
			t.Fatalf("%s counts %d, want %d", name, c.count(name), n)
		}
	}
}

// following is a world whose store a mirror keeps as its relay holds the events, with the control socket the relay's
// moderation orders it on, and the ban list it reads. The mirror's clock tells the test each wait it sets.
type following struct {
	*world
	waits    waits
	relay    rawRelay
	mirror   *mirror
	client   *control.Client
	bans     string // the ban list's file
	counted  *tally
	returned func() error // waits for the mirror's run to return, and gives what it returned
}

// newFollowing is a following world with the profile edited, whose relay stores every event in testdata/events.
func newFollowing(t *testing.T, edited map[string]any) *following {
	t.Helper()
	return startFollowing(t, edited, newRawRelay(0), nil)
}

// startFollowing starts a mirror of a store with the profile edited, as a following world: following live, reading
// stored events from stored, or from live when stored is nil, each of which it gives every event in testdata/events.
func startFollowing(t *testing.T, edited map[string]any, live rawRelay, stored *rawRelay) *following {
	t.Helper()
	w := &world{t: t, clock: testkit.NewManualClock(start), stored: map[string][]byte{}}
	p, err := newTestOpener(testFiles(t), w.clock).load(written(t, edited))
	if err != nil {
		t.Fatalf("the profile is refused: %v", err)
	}
	if w.store, err = newStore(func() *profile { return p }, w.clock.Now, w.log); err != nil {
		t.Fatal(err)
	}
	entries, err := os.ReadDir("testdata/events")
	if err != nil {
		t.Fatal(err)
	}
	var storedSource follow.Source
	if stored != nil {
		storedSource = *stored
	}
	for _, entry := range entries {
		raw := bytes.TrimSuffix(readTestdata(t, "events/"+entry.Name()), []byte("\n"))
		w.stored[strings.TrimSuffix(entry.Name(), ".json")] = raw
		live.storeJSON(t, raw)
		if stored != nil {
			stored.storeJSON(t, raw)
		}
	}
	f := &following{world: w, waits: waits{ManualClock: w.clock, set: make(chan time.Duration, 1024)}, relay: live,
		bans: filepath.Join(t.TempDir(), "bans"), counted: newTally()}
	if err := os.WriteFile(f.bans, nil, 0o600); err != nil {
		t.Fatal(err)
	}
	banned, err := banfile.OpenReader(f.bans, reload.Options{Now: w.clock.Now})
	if err != nil {
		t.Fatal(err)
	}
	if f.mirror, err = newMirror(w.store, live, storedSource, banned.List, f.waits, f.counted.add, w.log); err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	ran := make(chan error, 1)
	go func() { ran <- f.mirror.run(ctx) }()
	f.returned = sync.OnceValue(func() error { return <-ran })
	var reconciling sync.WaitGroup
	reconciling.Go(func() { f.mirror.keepReconciled(ctx) })
	path := filepath.Join(shortFolder(t), "search.sock")
	server, err := control.Listen(path, f.mirror.mux(), control.Options{})
	if err != nil {
		t.Fatal(err)
	}
	served := make(chan error, 1)
	go func() { served <- server.Serve(ctx) }()
	t.Cleanup(func() {
		cancel()
		_ = f.returned()
		reconciling.Wait()
		if err := <-served; err != nil {
			t.Errorf("the control socket: %v", err)
		}
	})
	f.client = control.NewClient(path)
	return f
}

// shortFolder is a new folder of the test's own, with a short path, as a socket's path fits in about a hundred bytes.
func shortFolder(t *testing.T) string {
	t.Helper()
	folder, err := os.MkdirTemp("", "search")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = os.RemoveAll(folder) })
	return folder
}

// waitLive waits for the mirror's first backfill to end, failing the test when the mirror stops first, or the
// backfill doesn't end within patience.
func (f *following) waitLive() {
	f.t.Helper()
	select {
	case <-f.mirror.live:
	case <-time.After(patience):
		f.t.Fatal("the first backfill never ended")
	}
}

// listing is a listing at d, made by the key author at created, whose title and content are words: as the test
// listings are, with an ID of n, and no signature that verifies, as nothing here checks one.
func listing(n int, author string, created int64, d, words string) []byte {
	written, _ := nostr.Event{ID: fmt.Sprintf("%064x", n), PubKey: author, CreatedAt: created, Kind: 30402,
		Tags: [][]string{{"d", d}, {"title", words}, {"published_at", strconv.FormatInt(created, 10)},
			{"t", "tools"}},
		Content: words, Sig: strings.Repeat("ef", 64)}.MarshalJSON()
	return written
}

// noBans is an empty ban list.
func noBans() *bans.List {
	return bans.Parse(nil)
}

// The keys of the test listings' authors.
const (
	seller = "abababababababababababababababababababababababababababababababab"
	buyer  = "cdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcd"
)

// later is a date after every test listing was made, and before the tests' start: 28 February 2026, at noon UTC.
const later int64 = 1772280000

func TestTheRelayServesWhatItsRelayHoldsAndWhatArrives(t *testing.T) {
	f := newFollowing(t, testProfile(t))
	f.waitLive()
	if got := f.answer(`["COUNT","c",{"search":"drill include:sold"}]`); !slices.Equal(got,
		[]string{`["COUNT","c",{"count":4}]`}) {
		t.Errorf("got %q, want the bits and the three drills its relay holds", got)
	}
	lathe := listing(7, seller, later, "lathe", "Wood lathe")
	f.relay.publishJSON(t, lathe)
	f.counted.waitFor(t, "put.added", 7)
	if got, want := f.answer(`["REQ","s",{"search":"lathe"}]`), []string{`["EVENT","s",` + string(lathe) + `]`,
		`["EOSE","s"]`}; !slices.Equal(got, want) {
		t.Errorf("the lathe that arrived:\n got %q\nwant %q", got, want)
	}
	// The second drill's author asks to delete it (NIP-09), and the request arrives.
	drill := rawOf(t, f.stored["drill-2"])
	request, _ := nostr.Event{ID: fmt.Sprintf("%064x", 8), PubKey: seller, CreatedAt: later, Kind: 5,
		Tags: [][]string{{"e", drill.ID}}, Sig: strings.Repeat("ef", 64)}.MarshalJSON()
	f.relay.publishJSON(t, request)
	f.counted.waitFor(t, "deletions", 1)
	if got := f.answer(`["COUNT","c",{"search":"drill include:sold"}]`); !slices.Equal(got,
		[]string{`["COUNT","c",{"count":3}]`}) {
		t.Errorf("got %q, want the drill its author deleted gone", got)
	}
	// The relay's moderation bans the buyer's key: a listing of theirs that arrives then is kept out.
	if err := banfile.NewWriter(f.bans, nil).Append(bans.Entry{Subject: bans.Key, Value: buyer, Why: "spam",
		Ticket: "case-1", At: start}); err != nil {
		t.Fatal(err)
	}
	f.clock.Advance(time.Second) // the ban list looks at its file at most once a second
	f.relay.publishJSON(t, listing(9, buyer, later, "vice", "Bench vice"))
	f.counted.waitFor(t, "events.banned", 1)
	if got := f.answer(`["REQ","s",{"search":"vice"}]`); !slices.Equal(got, []string{`["EOSE","s"]`}) {
		t.Errorf("the banned key's listing is served: %q", got)
	}
}

func TestAnEvictedListingLeavesTheResults(t *testing.T) {
	f := newFollowing(t, testProfile(t))
	f.waitLive()
	drill := rawOf(t, f.stored["drill-1"])
	ctx := context.Background()
	steps := []struct {
		name     string
		eviction contract.Eviction
		count    string // what COUNT gives for drill or saw, including sold listings, after it
	}{
		{"an event, by its ID", contract.Eviction{IDs: []string{drill.ID}}, `{"count":4}`},
		{"an address", contract.Eviction{Addresses: []string{"30402:" + seller + ":saw-1"}}, `{"count":3}`},
		{"a key", contract.Eviction{Keys: []string{buyer}}, `{"count":2}`},
		{"a blob, which search keeps none of", contract.Eviction{Hashes: []string{strings.Repeat("0", 64)}},
			`{"count":2}`},
	}
	for _, step := range steps {
		if err := f.client.Evict(ctx, step.eviction); err != nil {
			t.Fatalf("%s: Evict: %v", step.name, err)
		}
		if got, want := f.answer(`["COUNT","c",{"search":"drill include:sold"},{"search":"saw"}]`),
			[]string{`["COUNT","c",` + step.count + `]`}; !slices.Equal(got, want) {
			t.Errorf("%s: got %q, want %q", step.name, got, want)
		}
	}
	// What an eviction named stays out when its relay gives it later: a new version of the saw, and a listing of the
	// evicted key's.
	f.relay.publishJSON(t, listing(10, seller, later, "saw-1", "Circular saw, sharpened"),
		listing(11, buyer, later, "lathe", "Wood lathe"))
	f.counted.waitFor(t, "put.evicted", 2)
	if got := f.answer(`["REQ","s",{"search":"saw"},{"search":"lathe"}]`); !slices.Equal(got,
		[]string{`["EOSE","s"]`}) {
		t.Errorf("what the evictions named is served again: %q", got)
	}
	if got := f.answer(`["REQ","s",{"search":"cordless"}]`); !slices.Equal(got, []string{`["EOSE","s"]`}) {
		t.Errorf("the evicted drill is served: %q", got)
	}
}

func TestAReconcileDropsAListingTheRelayNoLongerHolds(t *testing.T) {
	f := newFollowing(t, testProfile(t))
	f.waitLive()
	saw, bench := rawOf(t, f.stored["saw-1"]), rawOf(t, f.stored["bench"])
	f.relay.Remove(saw.ID) // deleted on the relay's own machine: no message tells the follower
	if err := f.client.Reconcile(context.Background()); err != nil {
		t.Fatalf("Reconcile: %v", err)
	}
	if got := f.answer(`["REQ","s",{"search":"saw"}]`); !slices.Equal(got, []string{`["EOSE","s"]`}) {
		t.Errorf("a reconcile left the saw its relay no longer holds: %q", got)
	}
	if got := f.counted.count("reconciled.forgotten"); got != 1 {
		t.Errorf("reconciled.forgotten counts %d, want 1", got)
	}
	// Every few hours, the relay reconciles on its own.
	f.relay.Remove(bench.ID)
	f.waits.waitFor(t, reconcileEvery)
	f.clock.Advance(reconcileEvery)
	f.counted.waitFor(t, "reconciles", 2)
	if got := f.answer(`["REQ","s",{"search":"bench"}]`); !slices.Equal(got, []string{`["EOSE","s"]`}) {
		t.Errorf("the reconcile on the clock left the bench its relay no longer holds: %q", got)
	}
}

// TestACrowdedSecondIsReadWhole: an author may date more listings into one second than the relay gives in a read
// over its socket, so a relay whose stored events were read there would miss those past the relay's cap. Read through
// its scan, the second is read whole, and no stored event is read over the socket.
func TestACrowdedSecondIsReadWhole(t *testing.T) {
	socket, scan := newRawRelay(follow.DefaultPage), newRawRelay(0)
	for n := range follow.DefaultPage + 2 {
		crowd := listing(1000+n, seller, later, "crowd-"+strconv.Itoa(n), "Crowded "+strconv.Itoa(n))
		socket.storeJSON(t, crowd)
		scan.storeJSON(t, crowd)
	}
	edited := testProfile(t)
	edited["index"] = map[string]any{"docs": 1000, "tombstones": 1000, "postings": 1000}
	f := startFollowing(t, edited, socket, &scan)
	f.waitLive()
	want := `["COUNT","c",{"count":` + strconv.Itoa(follow.DefaultPage+2) + `}]`
	if got := f.answer(`["COUNT","c",{"search":"crowded"}]`); !slices.Equal(got, []string{want}) {
		t.Errorf("got %q, want %s", got, want)
	}
	for _, read := range socket.Requests() {
		if !read.Live {
			t.Errorf("a read of stored events over the socket: %+v", read.Filter)
		}
	}
}

func TestAnIndexFullBeforeTheFirstBackfillEndsStopsTheRelay(t *testing.T) {
	edited := testProfile(t)
	edited["index"] = map[string]any{"docs": 3, "tombstones": 100, "postings": 5}
	f := newFollowing(t, edited)
	if err := f.returned(); !errors.Is(err, errFull) {
		t.Errorf("the mirror returned %v, want %v", err, errFull)
	}
	select {
	case <-f.mirror.live:
		t.Error("the relay went live with part of what its relay holds")
	default:
	}
}

func TestAnIndexFullOnceLiveCountsWhatItCantTake(t *testing.T) {
	edited := testProfile(t)
	edited["index"] = map[string]any{"docs": 6, "tombstones": 100, "postings": 5}
	f := newFollowing(t, edited)
	f.waitLive()
	f.relay.publishJSON(t, listing(7, seller, later, "lathe", "Wood lathe"))
	f.counted.waitFor(t, "put.full", 1)
	if health, err := f.client.Health(context.Background()); err != nil || health != (contract.Health{Ready: true,
		State: "live"}) {
		t.Errorf("Health = %+v, %v; want the relay live still", health, err)
	}
}

func TestTheRelaysHealthIsItsFollowersState(t *testing.T) {
	w := newWorld(t)
	m, err := newMirror(w.store, newRawRelay(0), nil, noBans, w.clock, newTally().add, w.log)
	if err != nil {
		t.Fatal(err)
	}
	tests := []struct {
		state follow.State
		want  contract.Health
	}{
		{follow.Stopped, contract.Health{State: "stopped"}},
		{follow.Backfilling, contract.Health{State: "backfilling"}},
		{follow.Live, contract.Health{Ready: true, State: "live"}},
		{follow.Reconnecting, contract.Health{State: "reconnecting"}},
	}
	for _, test := range tests {
		m.enter(test.state)
		if got, err := m.Health(context.Background()); err != nil || got != test.want {
			t.Errorf("%v: Health = %+v, %v; want %+v", test.state, got, err, test.want)
		}
	}
}

func TestTheMirrorTakesOnlySourcesThatGiveEachEventsJSON(t *testing.T) {
	w := newWorld(t)
	for name, sources := range map[string][2]follow.Source{
		"a live source":   {followtest.NewSource(), newRawRelay(0)},
		"a stored source": {newRawRelay(0), followtest.NewSource()},
	} {
		if _, err := newMirror(w.store, sources[0], sources[1], noBans, w.clock, newTally().add, w.log); !errors.Is(err,
			errNoJSON) {
			t.Errorf("%s that gives events alone: got %v, want %v", name, err, errNoJSON)
		}
	}
}
