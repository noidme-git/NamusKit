package main

import (
	"bufio"
	"bytes"
	"errors"
	"net/netip"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"sync"
	"testing"

	"github.com/noidme-git/NamusKit/relay/gate/budget"
	"github.com/noidme-git/NamusKit/relay/search/index"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// world is a search relay's store with a profile, on a manual clock, holding what the fake source gave: every
// stored event in testdata/events, put in as a follower puts what its source reads; and a client's connection, in a
// read budget of the profile's limits, that the world's answers are read on.
type world struct {
	t      *testing.T
	clock  *testkit.ManualClock
	store  *store
	stored map[string][]byte // each event's bytes, as the source gave them, by its file's name
	spend  *budget.Connection
	lock   sync.Mutex
	logged []string // what the store logged
}

// newWorld is a world with the test profile, testdata/search.json.
func newWorld(t *testing.T) *world {
	t.Helper()
	return newWorldWith(t, testProfile(t))
}

// newWorldWith is a world with the profile edited, read as the test profile is read, beside the test catalogue.
func newWorldWith(t *testing.T, edited map[string]any) *world {
	t.Helper()
	w := newEmptyWorld(t, edited)
	w.putStored()
	return w
}

// newEmptyWorld is a world with the profile edited whose store holds nothing yet.
func newEmptyWorld(t *testing.T, edited map[string]any) *world {
	t.Helper()
	w := &world{t: t, clock: testkit.NewManualClock(start), stored: map[string][]byte{}}
	p, err := newTestOpener(testFiles(t), w.clock).load(profileText(t, edited))
	if err != nil {
		t.Fatalf("the profile is refused: %v", err)
	}
	if w.store, err = newStore(func() *profile { return p }, w.clock.Now, w.log); err != nil {
		t.Fatal(err)
	}
	w.openSpend()
	return w
}

// openSpend opens the world's client connection, which its answers are read on, in a read budget of the limits of
// the profile its store serves by now.
func (w *world) openSpend() {
	w.t.Helper()
	spend, decision, err := newBudgets(testKeyer(w.t), w.clock.Now).open(w.store.generation().profile.limits,
		netip.MustParseAddr("203.0.113.10"))
	if err != nil || decision.Refusal != "" {
		w.t.Fatalf("the world's connection isn't opened: %+v, %v", decision, err)
	}
	w.spend = spend
}

// log keeps a line the store logged.
func (w *world) log(line string) {
	w.lock.Lock()
	defer w.lock.Unlock()
	w.logged = append(w.logged, line)
}

// lines are the lines the store logged so far.
func (w *world) lines() []string {
	w.lock.Lock()
	defer w.lock.Unlock()
	return slices.Clone(w.logged)
}

// putStored gives the store every stored event in testdata/events, as the source gave it, failing the test when the
// store doesn't take one.
func (w *world) putStored() {
	w.t.Helper()
	entries, err := os.ReadDir("testdata/events")
	if err != nil {
		w.t.Fatal(err)
	}
	for _, entry := range entries {
		raw := bytes.TrimSuffix(readTestdata(w.t, "events/"+entry.Name()), []byte("\n"))
		w.stored[strings.TrimSuffix(entry.Name(), ".json")] = raw
		if outcome, err := w.store.put(rawOf(w.t, raw)); err != nil || outcome != index.Added {
			w.t.Fatalf("%s: got %q, %v, want it added", entry.Name(), outcome, err)
		}
	}
}

// answer is the relay's replies to message, which the seeds of FuzzAnswer hold, as text, failing the test on a fault in
// the relay.
func (w *world) answer(message string) []string {
	w.t.Helper()
	testkit.CheckSeeds(w.t, "FuzzAnswer", []byte(message))
	replies, _, err := w.store.generation().answer([]byte(message), w.spend)
	if err != nil {
		w.t.Fatalf("%s: %v", message, err)
	}
	texts := make([]string, len(replies))
	for at, reply := range replies {
		texts[at] = string(reply)
	}
	return texts
}

// exchange is one message a transcript's client sends, and the replies the relay answers it with, in order.
type exchange struct {
	line    int
	message string
	replies []string
}

// storedName is how a transcript gives a stored event's bytes: @{name}, for testdata/events/name.json.
var storedName = regexp.MustCompile(`@\{([a-z0-9-]+)\}`)

// transcript reads the golden transcript at path: each "> " line a message a client sends, and each "< " line after
// it one the relay answers with, @{name} standing for the bytes the source gave as testdata/events/name.json. Lines
// starting with # and blank lines are notes.
func (w *world) transcript(path string) []exchange {
	w.t.Helper()
	file, err := os.Open(path)
	if err != nil {
		w.t.Fatal(err)
	}
	defer file.Close()
	var exchanges []exchange
	lines := bufio.NewScanner(file)
	lines.Buffer(nil, 1<<20)
	for number := 1; lines.Scan(); number++ {
		line := lines.Text()
		expanded := func() string {
			return storedName.ReplaceAllStringFunc(line[2:], func(name string) string {
				raw, found := w.stored[storedName.FindStringSubmatch(name)[1]]
				if !found {
					w.t.Fatalf("%s:%d: no stored event %s", path, number, name)
				}
				return string(raw)
			})
		}
		switch {
		case line == "" || strings.HasPrefix(line, "#"):
		case strings.HasPrefix(line, "> "):
			exchanges = append(exchanges, exchange{line: number, message: expanded()})
		case strings.HasPrefix(line, "< ") && len(exchanges) > 0:
			last := &exchanges[len(exchanges)-1]
			last.replies = append(last.replies, expanded())
		default:
			w.t.Fatalf("%s:%d: neither a message, a reply nor a note", path, number)
		}
	}
	if err := lines.Err(); err != nil {
		w.t.Fatal(err)
	}
	return exchanges
}

// The golden transcripts, written by hand, each answered by a world of its own.
func TestTheGoldenTranscripts(t *testing.T) {
	paths, err := filepath.Glob("testdata/transcripts/*.txt")
	if err != nil || len(paths) == 0 {
		t.Fatalf("no transcripts: %v", err)
	}
	for _, path := range paths {
		t.Run(filepath.Base(path), func(t *testing.T) {
			w := newWorld(t)
			exchanges := w.transcript(path)
			if len(exchanges) == 0 {
				t.Fatal("a transcript with no message")
			}
			for _, x := range exchanges {
				if got := w.answer(x.message); !slices.Equal(got, x.replies) {
					t.Errorf("line %d: %s\n got %q\nwant %q", x.line, x.message, got, x.replies)
				}
			}
		})
	}
}

// A search sends each event in the bytes the source gave it, never written again: in another key order, with spaces,
// and with escapes a writer of this module wouldn't use.
func TestASearchSendsEachEventInTheBytesTheSourceGave(t *testing.T) {
	w := newWorld(t)
	words := map[string]string{"drill-1": "cordless", "drill-2": "hammer", "saw-1": "circular",
		"drill-3": "old include:sold", "bits": "bits", "bench": "bench"}
	for name, raw := range w.stored {
		got := w.answer(`["REQ","b",{"search":"` + words[name] + `"}]`)
		if want := []string{`["EVENT","b",` + string(raw) + `]`, `["EOSE","b"]`}; !slices.Equal(got, want) {
			t.Errorf("%s:\n got %q\nwant %q", name, got, want)
		}
	}
}

func TestAProfilesWordsReachTheClient(t *testing.T) {
	profile := testProfile(t)
	profile["words"] = map[string]any{"search.read-only": "this relay only searches"}
	profile["reasons"] = map[string]any{"ruleRefs": false}
	w := newWorldWith(t, profile)
	got := w.answer(`["EVENT",` + string(w.stored["bench"]) + `]`)
	want := []string{`["OK","0000000000000000000000000000000000000000000000000000000000000006",false,` +
		`"blocked: this relay only searches"]`}
	if !slices.Equal(got, want) {
		t.Errorf("\n got %q\nwant %q", got, want)
	}
}

// A fault writing a reply, one in the relay itself, ends its message's replies: the relay sends those before it, then
// closes the connection, so none after it goes, and the first fault is the one it closes for.
func TestAFaultWritingAReplyEndsItsMessagesReplies(t *testing.T) {
	first, second := errors.New("the first fault"), errors.New("a second fault")
	type added struct {
		reply string
		err   error
	}
	tests := []struct {
		name  string
		added []added // what the answer adds, in order: a reply, or a fault writing one
		sent  []string
		fault error
	}{
		{"no fault", []added{{reply: `["EVENT","q",{"id":"a"}]`}, {reply: `["EOSE","q"]`}},
			[]string{`["EVENT","q",{"id":"a"}]`, `["EOSE","q"]`}, nil},
		{"a fault after a reply", []added{{reply: `["EVENT","q",{"id":"a"}]`}, {err: first},
			{reply: `["EVENT","q",{"id":"b"}]`}, {reply: `["EOSE","q"]`}}, []string{`["EVENT","q",{"id":"a"}]`}, first},
		{"two faults", []added{{err: first}, {reply: `["EOSE","q"]`}, {err: second}}, nil, first},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			var out replies
			for _, a := range test.added {
				var reply []byte
				if a.err == nil {
					reply = []byte(a.reply)
				}
				out.add(reply, a.err)
			}
			written, _, err := out.done()
			sent := make([]string, len(written))
			for at, reply := range written {
				sent[at] = string(reply)
			}
			if !slices.Equal(sent, test.sent) || !errors.Is(err, test.fault) {
				t.Errorf("sent %q and closed for %v, want %q and %v", sent, err, test.sent, test.fault)
			}
		})
	}
}
