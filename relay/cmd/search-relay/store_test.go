package main

import (
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync/atomic"
	"syscall"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/reload"
	"github.com/noidme-git/NamusKit/relay/search/index"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// swapped is a world whose profile a test swaps, as a profile file changes under reload, starting with first.
type swapped struct {
	*world
	current atomic.Pointer[profile]
}

// newSwapped is a world on the test profile, whose profile swap changes.
func newSwapped(t *testing.T) *swapped {
	t.Helper()
	w := &swapped{world: &world{t: t, clock: testkit.NewManualClock(start), stored: map[string][]byte{}}}
	w.swap(testProfile(t))
	var err error
	w.store, err = newStore(w.current.Load, w.clock.Now, w.log)
	if err != nil {
		t.Fatal(err)
	}
	w.openSpend()
	w.putStored()
	return w
}

// swap makes profile the one the store's next message finds, read as the test profile is read.
func (w *swapped) swap(edited map[string]any) {
	w.t.Helper()
	p, err := newTestOpener(testFiles(w.t), w.clock).load(written(w.t, edited))
	if err != nil {
		w.t.Fatalf("the profile is refused: %v", err)
	}
	w.current.Store(p)
}

func TestAProfileLoadedAgainServesWhatTheStoreHeldByItsRules(t *testing.T) {
	w := newSwapped(t)
	search := `["REQ","s",{"search":"drill sort:price-asc"}]`
	before := w.answer(search)
	edited := testProfile(t)
	edited["doc"] = map[string]any{"kinds": []int{30402}}
	edited["budget"] = map[string]any{"maxLimit": 4}
	w.swap(edited)
	after := w.answer(search)
	want := []string{`["EVENT","s",` + string(w.stored["bits"]) + `]`, `["EVENT","s",` + string(w.stored["drill-3"]) +
		`]`, `["EVENT","s",` + string(w.stored["drill-1"]) + `]`, `["EVENT","s",` + string(w.stored["drill-2"]) + `]`,
		`["EOSE","s"]`}
	if !slices.Equal(after, want) {
		t.Errorf("by the profile that hides no status and serves four:\n got %q\nwant %q\n(before: %q)", after, want,
			before)
	}
	if got := w.lines(); !slices.Equal(got, []string{"the index is rebuilt by the profile loaded again: " +
		"6 documents taken, 0 left out"}) {
		t.Errorf("logged %q", got)
	}
	// A listing put from here on goes to the index the new profile serves from: a sold one is found.
	cheaper := strings.NewReplacer("0000000000000000000000000000000000000000000000000000000000000004",
		"0000000000000000000000000000000000000000000000000000000000000007", `"drill-3"`, `"drill-4"`, `"300"`, `"100"`).
		Replace(string(w.stored["drill-3"]))
	if outcome, err := w.store.put(rawOf(t, []byte(cheaper))); err != nil || outcome != index.Added {
		t.Fatalf("got %q, %v, want it added", outcome, err)
	}
	if got := w.answer(search); len(got) != 5 || got[0] != `["EVENT","s",`+cheaper+`]` {
		t.Errorf("the listing put after the rebuild isn't served first: %q", got)
	}
}

func TestAProfileWhoseIndexHoldsLessThanTheStoreIsRefused(t *testing.T) {
	w := newSwapped(t)
	edited := testProfile(t)
	edited["index"] = map[string]any{"docs": 4, "tombstones": 100, "postings": 5}
	edited["budget"] = map[string]any{"maxLimit": 1}
	w.swap(edited)
	for range 3 {
		if got := w.answer(`["COUNT","c",{"search":"drill"}]`); !slices.Equal(got, []string{`["COUNT","c",{"count":3}]`}) {
			t.Errorf("got %q, want the last profile's answer", got)
		}
	}
	if got := w.answer(`["REQ","s",{"search":"drill sort:new"}]`); len(got) != 4 {
		t.Errorf("got %d replies, want the last profile's three events and EOSE: %q", len(got), got)
	}
	if got := w.lines(); !slices.Equal(got, []string{"the profile loaded again is refused: its index holds 4 of the " +
		"6 documents the relay holds; the last one stays"}) {
		t.Errorf("logged %q, want the refusal once", got)
	}
}

// The store mirrors its relay: an author's request to delete their listing (NIP-09) takes it out at once, and one the
// relay no longer holds, as deleted on its own machine, leaves when a reconcile finds it gone, and is taken again
// when the relay takes it again.
func TestTheStoreMirrorsItsRelay(t *testing.T) {
	w := newWorld(t)
	drill, saw := rawOf(t, w.stored["drill-1"]), rawOf(t, w.stored["saw-1"])
	if got := w.answer(`["COUNT","c",{"search":"drill include:sold"}]`); !slices.Equal(got,
		[]string{`["COUNT","c",{"count":4}]`}) {
		t.Fatalf("got %q, want the bits and the three drills", got)
	}
	request := nostr.Event{ID: strings.Repeat("0", 63) + "9", PubKey: drill.PubKey, CreatedAt: drill.CreatedAt + 60,
		Kind: 5, Tags: [][]string{{"e", drill.ID}}}
	if err := w.store.delete(request); err != nil {
		t.Fatalf("delete: %v", err)
	}
	if got := w.store.forget([]string{saw.ID, drill.ID}); got != 1 {
		t.Errorf("forget = %d, want 1: the saw, as the drill was deleted already", got)
	}
	ids := []string{"bench", "bits", "drill-2", "drill-3"}
	for at, name := range ids {
		ids[at] = rawOf(t, w.stored[name]).ID
	}
	if got := w.store.ids(); !slices.Equal(got, ids) {
		t.Errorf("ids = %v, want %v", got, ids)
	}
	if got := w.answer(`["COUNT","c",{"search":"drill include:sold"}]`); !slices.Equal(got,
		[]string{`["COUNT","c",{"count":3}]`}) {
		t.Errorf("got %q, want the bits and the two drills left", got)
	}
	if outcome, err := w.store.put(saw); err != nil || outcome != index.Added {
		t.Errorf("the saw the relay took again: got %q, %v, want it added", outcome, err)
	}
	if outcome, err := w.store.put(drill); err != nil || outcome != index.Unchanged {
		t.Errorf("the deleted drill given again: got %q, %v, want %q, as its version stays out", outcome, err,
			index.Unchanged)
	}
}

// What an eviction named stays out across a profile loaded again: the index made by the new profile is given the
// last one's evictions before it takes a document.
func TestEvictionsOutliveAProfilesRebuild(t *testing.T) {
	w := newSwapped(t)
	bench := rawOf(t, w.stored["bench"])
	w.store.evict(index.Eviction{IDs: []string{bench.ID}})
	edited := testProfile(t)
	edited["budget"] = map[string]any{"maxLimit": 2}
	w.swap(edited)
	if got := w.answer(`["REQ","s",{"search":"bench"}]`); !slices.Equal(got, []string{`["EOSE","s"]`}) {
		t.Errorf("the profile loaded again serves the evicted bench: %q", got)
	}
	if outcome, err := w.store.put(bench); err != nil || outcome != index.Evicted {
		t.Errorf("the evicted bench given again: got %q, %v, want %q", outcome, err, index.Evicted)
	}
	if got := w.lines(); !slices.Equal(got, []string{"the index is rebuilt by the profile loaded again: " +
		"5 documents taken, 0 left out"}) {
		t.Errorf("logged %q", got)
	}
}

// The relay follows the kinds its profile searched when it started: a profile loaded again that searches others is
// refused, once, and the last one goes on serving, as only a restart follows other kinds.
func TestAProfileThatSearchesOtherKindsIsRefused(t *testing.T) {
	w := newSwapped(t)
	edited := testProfile(t)
	edited["doc"] = map[string]any{"kinds": []int{30402, 30403}, "hide": []string{"sold"}}
	w.swap(edited)
	for range 2 {
		if got := w.answer(`["COUNT","c",{"search":"drill"}]`); !slices.Equal(got,
			[]string{`["COUNT","c",{"count":3}]`}) {
			t.Errorf("got %q, want the last profile's answer", got)
		}
	}
	if got := w.lines(); !slices.Equal(got, []string{"the profile loaded again is refused: it searches other kinds " +
		"than the relay follows, which only a restart changes; the last one stays"}) {
		t.Errorf("logged %q, want the refusal once", got)
	}
}

// The command's profile, kept current by package reload: a change to the file reaches the next message, on the
// relay's clock, and a file that fails to load leaves the last profile serving.
func TestTheProfileIsLoadedAgainWhenItsFileChanges(t *testing.T) {
	folder := t.TempDir()
	for _, name := range []string{"search.json", "catalogue.json"} {
		if err := os.WriteFile(filepath.Join(folder, name), readTestdata(t, name), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	w := &world{t: t, clock: testkit.NewManualClock(start), stored: map[string][]byte{}}
	o := opener{files: os.DirFS(folder), scope: config.Scope{Profile: "search.json"}, about: about, now: w.clock.Now}
	hangups := make(chan os.Signal, 1)
	file, err := reload.Open(filepath.Join(folder, "search.json"), o.load,
		reload.Options{Now: w.clock.Now, Signals: hangups, Log: w.log})
	if err != nil {
		t.Fatal(err)
	}
	if w.store, err = newStore(file.Value, w.clock.Now, w.log); err != nil {
		t.Fatal(err)
	}
	w.openSpend()
	w.putStored()
	replace := func(profile map[string]any) {
		t.Helper()
		next := filepath.Join(folder, "next.json")
		if err := os.WriteFile(next, written(t, profile), 0o600); err != nil {
			t.Fatal(err)
		}
		if err := os.Rename(next, filepath.Join(folder, "search.json")); err != nil {
			t.Fatal(err)
		}
	}
	count := `["COUNT","c",{"search":"drill"}]`
	edited := testProfile(t)
	edited["doc"] = map[string]any{"kinds": []int{30402}}
	replace(edited)
	if got := w.answer(count); !slices.Equal(got, []string{`["COUNT","c",{"count":3}]`}) {
		t.Errorf("before a second passed: got %q, want the last profile's", got)
	}
	w.clock.Advance(time.Second)
	if got := w.answer(count); !slices.Equal(got, []string{`["COUNT","c",{"count":4}]`}) {
		t.Errorf("once the change was looked at: got %q, want the sold listing counted", got)
	}
	broken := testProfile(t)
	broken["v"] = 2
	replace(broken)
	w.clock.Advance(time.Second)
	if got := w.answer(count); !slices.Equal(got, []string{`["COUNT","c",{"count":4}]`}) {
		t.Errorf("with a profile that fails to load: got %q, want the last one's", got)
	}
	replace(testProfile(t))
	hangups <- syscall.SIGHUP
	if got := w.answer(count); !slices.Equal(got, []string{`["COUNT","c",{"count":3}]`}) {
		t.Errorf("on a hangup: got %q, want the profile loaded again", got)
	}
	want := []string{
		"reload search.json: loaded again",
		"the index is rebuilt by the profile loaded again: 6 documents taken, 0 left out",
		"reload search.json: kept the last good copy: $.v: a version of the search profile this relay doesn't read: 1",
		"reload search.json: loaded again",
		"the index is rebuilt by the profile loaded again: 6 documents taken, 0 left out",
	}
	if got := w.lines(); !slices.Equal(got, want) {
		t.Errorf("logged\n%q\nwant\n%q", got, want)
	}
}
