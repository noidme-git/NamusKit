package follow_test

import (
	"context"
	"encoding/json"
	"errors"
	"iter"
	"math"
	"net/http"
	"net/http/httptest"
	"reflect"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/follow/followtest"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// maxMessage is the longest message the tests' relays and sockets read, as a relay publishes its
// max_message_length.
const maxMessage = 1 << 20

// relayAt serves handle as a relay in the test's process, on loopback, calling it once for each connection a client
// opens, and gives its ws:// URL. It stops serving when the test ends.
func relayAt(t *testing.T, handle func(conn *ws.Conn)) string {
	t.Helper()
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		conn, err := ws.Accept(w, r, ws.Options{MaxMessage: maxMessage, Clock: testkit.NewManualClock(start())})
		if err != nil {
			t.Errorf("the relay took no connection: %v", err)
			return
		}
		handle(conn)
	}))
	t.Cleanup(server.Close)
	return "ws" + strings.TrimPrefix(server.URL, "http")
}

// fakeRelay is a relay in the test's process that answers NIP-01's REQ and CLOSE from a followtest.Source, as a
// relay does: a REQ's stored events, newest first and as many as its limit keeps, then EOSE, then the events that
// arrive, until a CLOSE or the connection's end. It records each message a client sends it.
type fakeRelay struct {
	url    string
	source *followtest.Source
	spell  func(nostr.Event) string // how it writes an event's JSON; nil means as MarshalJSON writes it

	lock     sync.Mutex
	received []string
}

// newFakeRelay serves source as a relay until the test ends.
func newFakeRelay(t *testing.T, source *followtest.Source) *fakeRelay {
	t.Helper()
	relay := &fakeRelay{source: source}
	relay.url = relayAt(t, relay.serve)
	return relay
}

// serve answers one connection's messages until it ends.
func (r *fakeRelay) serve(conn *ws.Conn) {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	subscriptions := map[string]context.CancelFunc{}
	for {
		_, data, err := conn.Read()
		if err != nil {
			return
		}
		r.lock.Lock()
		r.received = append(r.received, string(data))
		r.lock.Unlock()
		var values []json.RawMessage
		var label, subscription string
		if json.Unmarshal(data, &values) != nil || len(values) < 2 || json.Unmarshal(values[0], &label) != nil ||
			json.Unmarshal(values[1], &subscription) != nil {
			return
		}
		switch label {
		case "CLOSE":
			if stop, open := subscriptions[subscription]; open {
				stop()
			}
		case "REQ":
			filter, err := nostr.ParseFilter(values[2])
			if err != nil {
				return
			}
			read, stop := context.WithCancel(ctx)
			subscriptions[subscription] = stop
			arriving, _ := r.source.Events(read, filter, true)
			stored, _ := r.source.Events(read, filter, false)
			for e := range stored {
				send(conn, r.eventMessage(subscription, e))
			}
			send(conn, `["EOSE",`+quoted(subscription)+`]`)
			go func() {
				for e, err := range arriving {
					if err != nil {
						return
					}
					send(conn, r.eventMessage(subscription, e))
				}
			}()
		}
	}
}

// eventMessage is the EVENT the relay sends of e for subscription, with e's JSON as it spells it.
func (r *fakeRelay) eventMessage(subscription string, e nostr.Event) string {
	if r.spell == nil {
		return eventMessage(subscription, e)
	}
	return `["EVENT",` + quoted(subscription) + `,` + r.spell(e) + `]`
}

// messages gives the messages the relay received, in order.
func (r *fakeRelay) messages() []string {
	r.lock.Lock()
	defer r.lock.Unlock()
	return slices.Clone(r.received)
}

// send sends message as text.
func send(conn *ws.Conn, message string) {
	_ = conn.Write(ws.Text, []byte(message))
}

// quoted is text as a JSON string.
func quoted(text string) string {
	written, _ := json.Marshal(text)
	return string(written)
}

// eventMessage is the EVENT a relay sends of e for subscription.
func eventMessage(subscription string, e nostr.Event) string {
	written, _ := e.MarshalJSON()
	return `["EVENT",` + quoted(subscription) + `,` + string(written) + `]`
}

// socketOptions are the options the tests' sockets dial with: maxMessage, and a clock that moves only by hand, given.
func socketOptions(clock ws.Clock) follow.SocketOptions {
	return follow.SocketOptions{Dial: ws.DialOptions{Options: ws.Options{MaxMessage: maxMessage, Clock: clock}}}
}

// newSocket makes a socket source of the relay at url, on a clock that moves only by hand.
func newSocket(t *testing.T, url string) *follow.SocketSource {
	t.Helper()
	socket, err := follow.NewSocketSource(url, socketOptions(testkit.NewManualClock(start())))
	if err != nil {
		t.Fatal(err)
	}
	return socket
}

// ranged is what a read gave once it ended: its events' IDs as numbers, and the error it ended with.
type ranged struct {
	ids []int
	err error
}

// rangeAll ranges events to its end.
func rangeAll(events iter.Seq2[nostr.Event, error]) ranged {
	var got ranged
	var ids []string
	for e, err := range events {
		if err != nil {
			got.err = err
			break
		}
		ids = append(ids, e.ID)
	}
	got.ids = numbers(ids)
	return got
}

func TestAFollowerReadsARelayOverASocket(t *testing.T) {
	source := fake(event(1, note, at(-300)), event(2, note, at(-200)), event(3, note, at(-100)),
		event(9, giftWrap, at(-150)))
	relay := newFakeRelay(t, source)
	r := run(t, newSocket(t, relay.url), kinds(note), follow.Options{Page: 2, Window: 2})
	r.waitFor(t, follow.Live)
	source.Publish(event(4, note, at(0)), event(5, note, at(-50)), event(10, giftWrap, at(0)), event(6, note, at(1)))
	r.expect(t, 3, 2, 1, 4, 5, 6)
	r.stop(t)
}

func TestASocketSourceSendsNIP01sRequestAndClose(t *testing.T) {
	source := fake(event(1, note, at(-200)), event(2, note, at(-100)), event(3, note, at(-50)))
	relay := newFakeRelay(t, source)
	socket := newSocket(t, relay.url)

	until, limit := at(-60), int64(5)
	events, err := socket.Events(t.Context(), nostr.Filter{Kinds: []nostr.Kind{note}, Until: &until, Limit: &limit},
		false)
	if err != nil {
		t.Fatalf("a stored read: %v", err)
	}
	if got := rangeAll(events); !slices.Equal(got.ids, []int{2, 1}) || got.err != nil {
		t.Errorf("a stored read gave %v and %v, want [2 1] and its end", got.ids, got.err)
	}
	want := []string{`["REQ","follow",{"kinds":[1],"until":` + jsonNumber(until) + `,"limit":5}]`, `["CLOSE","follow"]`}
	if got := relay.messages(); !slices.Equal(got, want) {
		t.Errorf("a stored read sent\n%q\nwant\n%q", got, want)
	}

	ctx, cancel := context.WithCancel(t.Context())
	events, err = socket.Events(ctx, kinds(note), true)
	if err != nil {
		t.Fatalf("a live read: %v", err)
	}
	given := make(chan nostr.Event)
	ended := make(chan error, 1)
	go func() {
		for e, err := range events {
			if err != nil {
				ended <- err
				return
			}
			given <- e
		}
		ended <- nil
	}()
	source.Publish(event(4, note, at(0)))
	if got := <-given; got.ID != event(4, 0, 0).ID {
		t.Errorf("a live read gave %v, want the event that arrived", numbers([]string{got.ID}))
	}
	cancel()
	if err := <-ended; !errors.Is(err, context.Canceled) {
		t.Errorf("a live read whose context ended ended with %v, want context.Canceled", err)
	}
	want = append(want, `["REQ","follow",{"kinds":[1],"limit":0}]`, `["CLOSE","follow"]`)
	if got := relay.messages(); !slices.Equal(got, want) {
		t.Errorf("a live read sent\n%q\nwant\n%q", got[2:], want[2:])
	}
}

// jsonNumber is n as JSON writes it.
func jsonNumber(n int64) string {
	written, _ := json.Marshal(n)
	return string(written)
}

func TestASocketSourceKeepsToWhatARelaySends(t *testing.T) {
	closing := func(conn *ws.Conn) { _ = conn.Close(ws.GoingAway, "", start().Add(time.Hour)) }
	tests := []struct {
		name    string
		live    bool
		replies []string
		then    func(conn *ws.Conn) // what the relay does after its replies; nil: it reads on
		want    []int
		wantErr error // what the read ends with; nil: its end
	}{
		{name: "a stored read ends at EOSE",
			replies: []string{eventMessage("follow", event(2, note, 2)), eventMessage("follow", event(1, note, 1)),
				`["EOSE","follow"]`, eventMessage("follow", event(9, note, 9))},
			want: []int{2, 1}},
		{name: "a live read gives no stored event", live: true,
			replies: []string{eventMessage("follow", event(1, note, 1)), `["EOSE","follow"]`,
				eventMessage("follow", event(2, note, 2))},
			then: closing, want: []int{2}, wantErr: ws.CloseError{Code: ws.GoingAway}},
		{name: "another subscription's events, a notice and an OK are no read's",
			replies: []string{eventMessage("other", event(3, note, 3)), `["NOTICE","words"]`,
				`["OK","` + event(5, note, 5).ID + `",true,""]`, `["EOSE","other"]`,
				eventMessage("follow", event(1, note, 1)), `["EOSE","follow"]`},
			want: []int{1}},
		{name: "a CLOSED ends the read",
			replies: []string{eventMessage("follow", event(1, note, 1)), `["CLOSED","follow","rate-limited: slow down"]`},
			want:    []int{1}, wantErr: follow.ErrRelayClosed},
		{name: "a CLOSED before EOSE refuses a live read", live: true,
			replies: []string{`["CLOSED","follow","auth-required: who are you"]`},
			wantErr: follow.ErrRelayClosed},
		{name: "a message that doesn't read ends the read",
			replies: []string{eventMessage("follow", event(1, note, 1)), `["EVENT","follow",{"id":"x"}]`},
			want:    []int{1}, wantErr: follow.ErrRelayMessage},
		{name: "a binary message ends the read",
			then:    func(conn *ws.Conn) { _ = conn.Write(ws.Binary, []byte(`["EOSE","follow"]`)) },
			wantErr: follow.ErrRelayMessage},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			url := relayAt(t, func(conn *ws.Conn) {
				if _, _, err := conn.Read(); err != nil {
					return
				}
				for _, reply := range test.replies {
					send(conn, reply)
				}
				if test.then != nil {
					test.then(conn)
				}
				for {
					if _, _, err := conn.Read(); err != nil {
						return
					}
				}
			})
			events, err := newSocket(t, url).Events(t.Context(), kinds(note), test.live)
			got := ranged{err: err}
			if err == nil {
				got = rangeAll(events)
			}
			if !slices.Equal(got.ids, test.want) {
				t.Errorf("gave %v, want %v", got.ids, test.want)
			}
			var closed ws.CloseError
			switch {
			case test.wantErr == nil && got.err != nil, test.wantErr != nil && got.err == nil:
				t.Errorf("ended with %v, want %v", got.err, test.wantErr)
			case errors.As(test.wantErr, &closed):
				var gotClosed ws.CloseError
				if !errors.As(got.err, &gotClosed) || gotClosed.Code != closed.Code {
					t.Errorf("ended with %v, want %v", got.err, test.wantErr)
				}
			case test.wantErr != nil && !errors.Is(got.err, test.wantErr):
				t.Errorf("ended with %v, want %v", got.err, test.wantErr)
			}
			if got.err != nil && (strings.Contains(got.err.Error(), "slow down") ||
				strings.Contains(got.err.Error(), "who are you")) {
				t.Errorf("the error %q repeats the relay's words", got.err)
			}
		})
	}
}

func TestASocketSourceReadsAnEventTheRelayTookAtItsLimit(t *testing.T) {
	const limit = 4096
	// sized is an event with as much content as makes the message its author publishes, ["EVENT",e], size bytes long.
	sized := func(size int) nostr.Event {
		e := event(1, note, at(0))
		written, _ := e.MarshalJSON()
		e.Content = strings.Repeat("a", size-len(`["EVENT",`+string(written)+`]`))
		return e
	}
	tests := []struct {
		name       string
		maxMessage int64   // the relay's max_message_length, as the socket source is given it
		published  int     // how long ["EVENT",e] is, as its author published it
		want       []int   // the events the read gives
		wantCode   ws.Code // the close code the read ends with; zero: it ends at EOSE
	}{
		{"an event the relay took at its limit", limit, limit, []int{1}, 0},
		{"an event a byte over the limit, which the relay never took", limit, limit + 1, nil, ws.MessageTooBig},
		{"a limit as large as a message's length can be", math.MaxInt64, limit, []int{1}, 0},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			e := sized(test.published)
			url := relayAt(t, func(conn *ws.Conn) {
				if _, _, err := conn.Read(); err != nil {
					return
				}
				send(conn, eventMessage("follow", e))
				send(conn, `["EOSE","follow"]`)
				for {
					if _, _, err := conn.Read(); err != nil {
						return
					}
				}
			})
			opts := socketOptions(testkit.NewManualClock(start()))
			opts.Dial.MaxMessage = test.maxMessage
			socket, err := follow.NewSocketSource(url, opts)
			if err != nil {
				t.Fatal(err)
			}
			events, err := socket.Events(t.Context(), kinds(note), false)
			if err != nil {
				t.Fatalf("a stored read: %v", err)
			}
			got := rangeAll(events)
			if !slices.Equal(got.ids, test.want) {
				t.Errorf("gave %v, want %v", got.ids, test.want)
			}
			var closed ws.CloseError
			switch {
			case test.wantCode == 0 && got.err != nil:
				t.Errorf("ended with %v, want its end at EOSE", got.err)
			case test.wantCode != 0 && (!errors.As(got.err, &closed) || closed.Code != test.wantCode):
				t.Errorf("ended with %v, want a close with %d", got.err, test.wantCode)
			}
		})
	}
}

func TestASocketSourceDropsARelayThatStopsAnswering(t *testing.T) {
	url := relayAt(t, func(conn *ws.Conn) {
		if _, _, err := conn.Read(); err != nil {
			return
		}
		send(conn, `["EOSE","follow"]`)
		<-t.Context().Done() // reads nothing more, so it answers no ping
	})
	clock := newWatchedClock()
	opts := socketOptions(clock)
	opts.Ping = 10 * time.Second
	socket, err := follow.NewSocketSource(url, opts)
	if err != nil {
		t.Fatal(err)
	}
	events, err := socket.Events(t.Context(), kinds(note), true)
	if err != nil {
		t.Fatalf("a live read: %v", err)
	}
	ended := make(chan ranged, 1)
	go func() { ended <- rangeAll(events) }()
	clock.expectWait(t, 10*time.Second) // until the ping
	clock.expectWait(t, 10*time.Second) // until its pong
	if got := <-ended; !errors.Is(got.err, ws.ErrNoPong) {
		t.Errorf("a read of a relay that stopped answering ended with %v, want ws.ErrNoPong", got.err)
	}
}

func TestNewSocketSourceRefusesOptionsOutOfRange(t *testing.T) {
	clock := testkit.NewManualClock(start())
	noLimit := socketOptions(clock)
	noLimit.Dial.MaxMessage = 0
	negativePing := socketOptions(clock)
	negativePing.Ping = -time.Second
	for name, opts := range map[string]follow.SocketOptions{"no message limit": noLimit,
		"a ping below zero": negativePing} {
		if _, err := follow.NewSocketSource("ws://[::1]:7777/", opts); !errors.Is(err, follow.ErrOptions) {
			t.Errorf("%s: NewSocketSource returned %v, want ErrOptions", name, err)
		}
	}
}

func TestAFollowerAndItsSocketTakeOneClock(t *testing.T) {
	if followers, sockets := reflect.TypeFor[follow.Clock](), reflect.TypeFor[ws.Clock](); followers != sockets {
		t.Errorf("a follower takes a %v and a socket a %v, want one clock type", followers, sockets)
	}
}
