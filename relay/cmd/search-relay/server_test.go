package main

import (
	"bytes"
	"context"
	"errors"
	"net"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/search/index"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// route is the path the test relay answers at, as an instance's route gives one.
const route = "/search"

// patience is how long a test waits for the relay to set a wait on its clock: far longer than that takes, so it
// bounds only a test that would otherwise wait forever.
const patience = time.Minute

func TestTheInformationDocumentGoesToWhoAsksForIt(t *testing.T) {
	w := newWorld(t)
	handler := &server{store: w.store, route: route, clock: w.clock, log: w.log}
	information := bytes.TrimSpace(readTestdata(t, "nip11.json"))
	tests := []struct {
		name    string
		method  string
		path    string
		accept  string
		status  int
		body    []byte // the document, when the answer gives it
		allowed bool   // the answer gives the CORS headers NIP-11 asks for
	}{
		{"asked for", http.MethodGet, route, "application/nostr+json", http.StatusOK, information, true},
		{"asked for among others", http.MethodGet, route, "text/html, Application/Nostr+JSON; q=0.9", http.StatusOK,
			information, true},
		{"a browser's preflight", http.MethodOptions, route, "", http.StatusNoContent, nil, true},
		{"refused by its weight", http.MethodGet, route, "application/nostr+json;q=0", http.StatusBadRequest, nil,
			false},
		{"at another path", http.MethodGet, "/other", "application/nostr+json", http.StatusNotFound, nil, false},
		{"neither the document nor a handshake", http.MethodGet, route, "text/html", http.StatusBadRequest, nil,
			false},
		{"a method no handshake takes", http.MethodPost, route, "", http.StatusMethodNotAllowed, nil, false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			request := httptest.NewRequestWithContext(t.Context(), test.method, test.path, nil)
			if test.accept != "" {
				request.Header.Set("Accept", test.accept)
			}
			answer := httptest.NewRecorder()
			handler.ServeHTTP(answer, request)
			if answer.Code != test.status {
				t.Fatalf("status %d, want %d", answer.Code, test.status)
			}
			if test.body != nil {
				if got := answer.Header().Get("Content-Type"); got != "application/nostr+json" {
					t.Errorf("Content-Type %q", got)
				}
				if !bytes.Equal(answer.Body.Bytes(), test.body) {
					t.Errorf("the document is\n%s\nwant\n%s", answer.Body.Bytes(), test.body)
				}
			}
			header := answer.Header()
			allowed := header.Get("Access-Control-Allow-Origin") == "*" &&
				header.Get("Access-Control-Allow-Headers") == "*" &&
				header.Get("Access-Control-Allow-Methods") == "GET, OPTIONS"
			if allowed != test.allowed {
				t.Errorf("CORS headers given: %v, want %v (%v)", allowed, test.allowed, header)
			}
		})
	}
}

func TestAHandshakeOnceTheRelayStopsIsRefused(t *testing.T) {
	w := newWorld(t)
	handler := &server{store: w.store, route: route, clock: w.clock, log: w.log}
	handler.open.wait()
	request := httptest.NewRequestWithContext(t.Context(), http.MethodGet, route, nil)
	for name, value := range map[string]string{"Upgrade": "websocket", "Connection": "Upgrade",
		"Sec-WebSocket-Version": "13", "Sec-WebSocket-Key": "dGhlIHNhbXBsZSBub25jZQ=="} {
		request.Header.Set(name, value)
	}
	answer := httptest.NewRecorder()
	handler.ServeHTTP(answer, request)
	if answer.Code != http.StatusServiceUnavailable {
		t.Errorf("status %d, want %d", answer.Code, http.StatusServiceUnavailable)
	}
}

// live is a search relay serving a world's store at route on loopback, as the command serves it.
type live struct {
	*world
	url     string
	counted *tally             // what it counted
	budgets *budgets           // the read budget its connections spend
	cancel  context.CancelFunc // tells the relay to stop
	served  func() error       // waits for the relay to stop, and gives what serve returned
}

// serveWorld serves w's store at route on a loopback port, its connections on clock, until the test stops it or
// ends, as the command serves it: behind a front that gives each client's address in clientHeader (dialFrom).
func serveWorld(t *testing.T, w *world, clock ws.Clock) *live {
	t.Helper()
	listener, err := net.Listen("tcp", loopback(0))
	if err != nil {
		t.Fatal(err)
	}
	return serveOn(t, w, clock, listener)
}

// serveOn serves as serveWorld does, on listener, whose address is a loopback port.
func serveOn(t *testing.T, w *world, clock ws.Clock, listener net.Listener) *live {
	t.Helper()
	ctx, cancel := context.WithCancel(t.Context())
	counted := newTally()
	s := &server{store: w.store, route: route, clock: clock, log: w.log, count: counted.add,
		budgets: newBudgets(testKeyer(t), w.clock.Now), clientHeader: clientHeader}
	returned := make(chan error, 1)
	go func() { returned <- serve(ctx, listener, s) }()
	l := &live{world: w, url: "ws://" + listener.Addr().String() + route, counted: counted, budgets: s.budgets,
		cancel: cancel, served: sync.OnceValue(func() error { return <-returned })}
	t.Cleanup(func() {
		cancel()
		_ = l.served()
	})
	return l
}

// dial opens a client's connection to the relay past its front, so it gives no address, failing the test when it
// can't. The client ends it when the test ends, before the relay stops, so the relay's close as going away doesn't
// wait on the test's clock for a client that no longer reads.
func (l *live) dial() *ws.Conn {
	l.t.Helper()
	conn, err := ws.Dial(l.t.Context(), l.url, ws.DialOptions{Options: ws.Options{MaxMessage: 1 << 20}})
	if err != nil {
		l.t.Fatal(err)
	}
	l.t.Cleanup(func() { _ = conn.Close(ws.NormalClosure, "", time.Now().Add(ws.DefaultCloseWait)) })
	return conn
}

// send sends message, failing the test when it can't.
func send(t *testing.T, conn *ws.Conn, kind ws.Kind, message string) {
	t.Helper()
	if err := conn.Write(kind, []byte(message)); err != nil {
		t.Fatal(err)
	}
}

// receive reads the relay's next count messages, as text, failing the test when it can't.
func receive(t *testing.T, conn *ws.Conn, count int) []string {
	t.Helper()
	var got []string
	for range count {
		kind, message, err := conn.Read()
		if err != nil || kind != ws.Text {
			t.Fatalf("after %q: %v, a message of kind %d", got, err, kind)
		}
		got = append(got, string(message))
	}
	return got
}

// isClose reports whether err is a close with code.
func isClose(err error, code ws.Code) bool {
	closed, isClosed := errors.AsType[ws.CloseError](err)
	return isClosed && closed.Code == code
}

func TestAClientSearchesOverWebSocket(t *testing.T) {
	w := newWorld(t)
	l := serveWorld(t, w, w.clock)
	conn := l.dial()
	send(t, conn, ws.Text, `["REQ","q1",{"search":"drill sort:price-asc"}]`)
	send(t, conn, ws.Text, `["REQ","q2",{"search":"lathe"}]`)
	want := []string{`["EVENT","q1",` + string(l.stored["bits"]) + `]`,
		`["EVENT","q1",` + string(l.stored["drill-1"]) + `]`, `["EVENT","q1",` + string(l.stored["drill-2"]) + `]`,
		`["EOSE","q1"]`, `["EOSE","q2"]`}
	if got := receive(t, conn, len(want)); !slices.Equal(got, want) {
		t.Errorf("\n got %q\nwant %q", got, want)
	}
	// No live updates: a lathe, put once q2 ended, isn't sent to it, though its search finds it; the next message
	// the client gets answers its next one.
	lathe := strings.NewReplacer("0000000000000000000000000000000000000000000000000000000000000006",
		"0000000000000000000000000000000000000000000000000000000000000007", `"bench"`, `"lathe"`,
		"Work bench", "Wood lathe").Replace(string(l.stored["bench"]))
	if outcome, err := l.store.put(rawOf(t, []byte(lathe))); err != nil || outcome != index.Added {
		t.Fatalf("got %q, %v, want it added", outcome, err)
	}
	send(t, conn, ws.Text, `["COUNT","c1",{"search":"lathe"}]`)
	send(t, conn, ws.Text, `["EVENT",`+string(l.stored["bench"])+`]`)
	send(t, conn, ws.Binary, `["REQ","q3",{"search":"lathe"}]`)
	want = []string{`["COUNT","c1",{"count":1}]`,
		`["OK","0000000000000000000000000000000000000000000000000000000000000006",false,` +
			`"blocked: this relay is read-only [search.read-only]"]`,
		`["NOTICE","invalid: a message this relay can't read [search.message]"]`}
	if got := receive(t, conn, len(want)); !slices.Equal(got, want) {
		t.Errorf("\n got %q\nwant %q", got, want)
	}
	// The relay stops: it closes the connection as going away, and returns once it's closed.
	l.cancel()
	if _, _, err := conn.Read(); !isClose(err, ws.GoingAway) {
		t.Errorf("got %v, want a close going away", err)
	}
	if err := l.served(); err != nil {
		t.Errorf("serve: %v", err)
	}
	if lines, want := l.lines(), []string{"serving", "stopped"}; !slices.Equal(lines, want) {
		t.Errorf("logged %q, want %q", lines, want)
	}
}

func TestAMessageOverTheProfilesLimitClosesTheConnection(t *testing.T) {
	edited := testProfile(t)
	edited["maxMessage"] = 256
	w := newWorldWith(t, edited)
	conn := serveWorld(t, w, w.clock).dial()
	send(t, conn, ws.Text, `["REQ","q1",{"search":"`+strings.Repeat("drill ", 50)+`"}]`)
	if _, _, err := conn.Read(); !isClose(err, ws.MessageTooBig) {
		t.Errorf("got %v, want a close for a message too big", err)
	}
}

// waits is a world's clock that tells the test each wait the relay sets on it, so the test moves the clock on only
// once the relay waits.
type waits struct {
	*testkit.ManualClock
	set chan time.Duration
}

// After sets a wait of d on the clock, and tells the test.
func (c waits) After(d time.Duration) <-chan time.Time {
	fire := c.ManualClock.After(d)
	c.set <- d
	return fire
}

// waitFor waits until the relay sets a wait of d, passing over waits of other lengths, failing the test when none
// comes within patience.
func (c waits) waitFor(t *testing.T, d time.Duration) {
	t.Helper()
	timeout := time.After(patience)
	for {
		select {
		case set := <-c.set:
			if set == d {
				return
			}
		case <-timeout:
			t.Fatalf("the relay set no wait of %s", d)
		}
	}
}

func TestTheRelayDropsAConnectionThatDoesntAnswerItsPing(t *testing.T) {
	for _, answers := range []bool{true, false} {
		name := map[bool]string{true: "one that answers stays", false: "one that doesn't goes"}[answers]
		t.Run(name, func(t *testing.T) {
			w := newWorld(t)
			clock := waits{ManualClock: w.clock, set: make(chan time.Duration, 64)}
			conn := serveWorld(t, w, clock).dial()
			if answers {
				// A client answers pings as it reads.
				go func() {
					for {
						if _, _, err := conn.Read(); err != nil {
							return
						}
					}
				}()
			}
			clock.waitFor(t, pingEvery)
			clock.Advance(pingEvery)
			clock.waitFor(t, pongWait)
			if answers {
				clock.waitFor(t, pingEvery) // the pong came: the next ping waits its turn
				return
			}
			clock.Advance(pongWait)
			if _, _, err := conn.Read(); !errors.Is(err, ws.ErrLost) {
				t.Errorf("got %v, want the connection lost", err)
			}
		})
	}
}

// failingOnce is a listener whose first Accept fails as a network can for a moment, which an HTTP server writes a
// line to its error log for, and accepts again after.
type failingOnce struct {
	net.Listener
	failed atomic.Bool
}

// Accept fails the first time, and accepts from then on.
func (l *failingOnce) Accept() (net.Conn, error) {
	if l.failed.CompareAndSwap(false, true) {
		return nil, momentaryError{}
	}
	return l.Listener.Accept()
}

// momentaryError is a network's failure that passes, as a net.Error reports one.
type momentaryError struct{}

// Error says what failed.
func (momentaryError) Error() string { return "a moment's failure" }

// Timeout reports that the failure isn't a timeout.
func (momentaryError) Timeout() bool { return false }

// Temporary reports that the failure passes.
func (momentaryError) Temporary() bool { return true }

// The HTTP server's own error log, whose lines can name clients' addresses, writes nothing: the relay counts each of
// its lines, here the one it writes when accepting a connection fails for a moment, and serves on.
func TestTheHTTPServersErrorLogIsCountedNotWritten(t *testing.T) {
	w := newWorld(t)
	listener, err := net.Listen("tcp", loopback(0))
	if err != nil {
		t.Fatal(err)
	}
	l := serveOn(t, w, w.clock, &failingOnce{Listener: listener})
	if got, want := ask(t, l.dial(), `["COUNT","c",{"search":"drill"}]`, 1),
		[]string{`["COUNT","c",{"count":3}]`}; !slices.Equal(got, want) {
		t.Errorf("got %q, want %q", got, want)
	}
	if got := l.counted.count(countHTTPErrors); got != 1 {
		t.Errorf("%s counts %d, want 1", countHTTPErrors, got)
	}
	if lines, want := l.lines(), []string{"serving"}; !slices.Equal(lines, want) {
		t.Errorf("logged %q, want %q", lines, want)
	}
}

// deadlineListener is a listener whose connections record the deadlines set on them.
type deadlineListener struct {
	net.Listener
	conns chan *deadlineConn // each connection accepted, in turn
}

// Accept accepts a connection, and hands it to the test as it hands it to the server.
func (l *deadlineListener) Accept() (net.Conn, error) {
	conn, err := l.Listener.Accept()
	if err != nil {
		return nil, err
	}
	recorded := &deadlineConn{Conn: conn}
	l.conns <- recorded
	return recorded, nil
}

// deadlineConn is a connection that records the deadlines set on it: how many reads and writes were bounded, and the
// last deadline of each.
type deadlineConn struct {
	net.Conn
	lock                  sync.Mutex
	readsSet, writesSet   int
	lastRead, lastWritten time.Time
}

func (c *deadlineConn) SetDeadline(t time.Time) error {
	c.record(t, true, true)
	return c.Conn.SetDeadline(t)
}

func (c *deadlineConn) SetReadDeadline(t time.Time) error {
	c.record(t, true, false)
	return c.Conn.SetReadDeadline(t)
}

func (c *deadlineConn) SetWriteDeadline(t time.Time) error {
	c.record(t, false, true)
	return c.Conn.SetWriteDeadline(t)
}

func (c *deadlineConn) record(t time.Time, read, write bool) {
	c.lock.Lock()
	defer c.lock.Unlock()
	if read {
		c.lastRead = t
		if !t.IsZero() {
			c.readsSet++
		}
	}
	if write {
		c.lastWritten = t
		if !t.IsZero() {
			c.writesSet++
		}
	}
}

// TestAWebSocketConnectionKeepsNoDeadlineOfTheServers: the HTTP server bounds a request's read and its answer, and
// once the request is a WebSocket's handshake, the connection is taken over from the server with neither deadline left
// on it, so a session outlives the server's bounds on a request, timed by its own waits alone: its pings and their
// pongs.
func TestAWebSocketConnectionKeepsNoDeadlineOfTheServers(t *testing.T) {
	w := newWorld(t)
	listener, err := net.Listen("tcp", loopback(0))
	if err != nil {
		t.Fatal(err)
	}
	recorded := &deadlineListener{Listener: listener, conns: make(chan *deadlineConn, 1)}
	l := serveOn(t, w, w.clock, recorded)
	if got, want := ask(t, l.dial(), `["COUNT","c",{"search":"drill"}]`, 1),
		[]string{`["COUNT","c",{"count":3}]`}; !slices.Equal(got, want) {
		t.Fatalf("got %q, want %q", got, want)
	}
	conn := <-recorded.conns
	conn.lock.Lock()
	defer conn.lock.Unlock()
	if conn.readsSet == 0 || conn.writesSet == 0 {
		t.Errorf("the server bounded %d reads and %d writes of the handshake, want each bounded", conn.readsSet,
			conn.writesSet)
	}
	if !conn.lastRead.IsZero() || !conn.lastWritten.IsZero() {
		t.Errorf("the session's connection keeps the deadlines %v and %v, want none", conn.lastRead, conn.lastWritten)
	}
}
