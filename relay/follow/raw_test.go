package follow_test

import (
	"context"
	"encoding/json"
	"fmt"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/follow/followtest"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// respelled is e's JSON as a relay may have stored it, which reads as the same event: its keys in another order than
// MarshalJSON's, spaces between them, and each letter of its content escaped.
func respelled(e nostr.Event) string {
	tags, _ := json.Marshal(e.Tags)
	var content strings.Builder
	for _, letter := range e.Content {
		fmt.Fprintf(&content, `\u%04x`, letter)
	}
	return fmt.Sprintf(`{ "sig": %q, "content": "%s", "tags": %s, "kind": %d, "created_at": %d, "pubkey": %q, `+
		`"id": %q }`, e.Sig, content.String(), tags, e.Kind, e.CreatedAt, e.PubKey, e.ID)
}

// newRespellingRelay serves source as newFakeRelay does, writing each event's JSON as respelled writes it.
func newRespellingRelay(t *testing.T, source *followtest.Source) *fakeRelay {
	t.Helper()
	relay := &fakeRelay{source: source, spell: respelled}
	relay.url = relayAt(t, relay.serve)
	return relay
}

// worded is a test event with content, so its respelled JSON holds escapes.
func worded(n int, createdAt int64, content string) nostr.Event {
	e := event(n, note, createdAt)
	e.Content = content
	return e
}

// takeRaw ranges raws to its end, or to its first error, and gives what it gave.
func takeRaw(t *testing.T, raws func(func(follow.Raw, error) bool)) []follow.Raw {
	t.Helper()
	var got []follow.Raw
	for raw, err := range raws {
		if err != nil {
			t.Fatalf("the read ended with %v", err)
		}
		got = append(got, raw)
	}
	return got
}

// expectRaw checks raws are the events given, in order, each with its JSON as respelled writes it.
func expectRaw(t *testing.T, raws []follow.Raw, events ...nostr.Event) {
	t.Helper()
	if len(raws) != len(events) {
		t.Fatalf("gave %d events, want %d", len(raws), len(events))
	}
	for at, e := range events {
		if raws[at].ID != e.ID || raws[at].Content != e.Content {
			t.Errorf("event %d: got %v, want %v", at, numbers([]string{raws[at].ID}), numbers([]string{e.ID}))
		}
		if want := respelled(e); string(raws[at].JSON) != want {
			t.Errorf("event %d's JSON:\n got %s\nwant %s", at, raws[at].JSON, want)
		}
	}
}

func TestASocketSourceGivesEachEventsJSONAsTheRelaySentIt(t *testing.T) {
	older, newer := worded(1, at(-200), "a saw"), worded(2, at(-100), "a drill")
	source := fake(older, newer)
	socket := newSocket(t, newRespellingRelay(t, source).url)
	stored, err := socket.RawEvents(t.Context(), kinds(note), false)
	if err != nil {
		t.Fatal(err)
	}
	expectRaw(t, takeRaw(t, stored), newer, older)

	ctx, cancel := context.WithCancel(t.Context())
	defer cancel()
	live, err := socket.RawEvents(ctx, kinds(note), true)
	if err != nil {
		t.Fatal(err)
	}
	arrived := worded(3, at(0), "a bench")
	source.Publish(arrived)
	for raw, err := range live {
		if err != nil {
			t.Fatalf("the live read ended with %v", err)
		}
		expectRaw(t, []follow.Raw{raw}, arrived)
		break
	}
}

func TestAScanGivesEachEventsJSONAsItsCommandPrintedIt(t *testing.T) {
	// More lines than the scan's first buffer holds, so a reader that kept a line's bytes in it would see them
	// written over by the lines after.
	var events []nostr.Event
	var out strings.Builder
	for n := 1; n <= 400; n++ {
		e := worded(n, at(int64(-n)), strings.Repeat("a cordless drill, ", 4))
		events = append(events, e)
		out.WriteString(respelled(e) + "\n")
	}
	scan, _ := scanSource(t, fakeScanScript{"out": out.String()}, nil, follow.ScanOptions{})
	raws, err := scan.RawEvents(t.Context(), kinds(note), false)
	if err != nil {
		t.Fatal(err)
	}
	expectRaw(t, takeRaw(t, raws), events...)
}

func TestRunRawHandsOnEachEventWithItsJSON(t *testing.T) {
	stored := []nostr.Event{worded(2, at(-100), "a drill"), worded(1, at(-200), "a saw")}
	var out strings.Builder
	for _, e := range stored {
		out.WriteString(respelled(e) + "\n")
	}
	scan, _ := scanSource(t, fakeScanScript{"out": out.String()}, nil, follow.ScanOptions{})
	live := fake()
	socket := newSocket(t, newRespellingRelay(t, live).url)
	states := make(chan follow.State, 16)
	follower, err := follow.New(socket, kinds(note), follow.Options{Stored: scan, Clock: newWatchedClock(),
		OnState: func(s follow.State) { states <- s }})
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(t.Context())
	handed := make(chan follow.Raw, 16)
	done := make(chan error, 1)
	go func() { done <- follower.RunRaw(ctx, func(r follow.Raw) error { handed <- r; return nil }) }()
	defer func() {
		cancel()
		<-done
	}()
	for state := range states {
		if state == follow.Live {
			break
		}
	}
	arrived := worded(3, at(0), "a bench")
	live.Publish(arrived)
	var got []follow.Raw
	for range 3 {
		got = append(got, <-handed)
	}
	expectRaw(t, got, stored[0], stored[1], arrived)
}

func TestRunRawHandsOnNoJSONFromASourceThatGivesEventsAlone(t *testing.T) {
	e := worded(1, at(-100), "a saw")
	follower, err := follow.New(fake(e), kinds(note), follow.Options{Mode: follow.BackfillOnly})
	if err != nil {
		t.Fatal(err)
	}
	var got []follow.Raw
	if err := follower.RunRaw(t.Context(), func(r follow.Raw) error { got = append(got, r); return nil }); err != nil {
		t.Fatal(err)
	}
	if len(got) != 1 || got[0].ID != e.ID || got[0].JSON != nil {
		t.Errorf("handed on %+v; want the one event, with no JSON, as its source gives none", got)
	}
}
