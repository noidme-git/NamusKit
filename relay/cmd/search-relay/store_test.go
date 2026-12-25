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
	if outcome, err := w.store.put([]byte(cheaper)); err != nil || outcome != index.Added {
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
