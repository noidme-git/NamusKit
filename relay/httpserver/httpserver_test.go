package httpserver_test

import (
	"bufio"
	"context"
	"errors"
	"io"
	"net"
	"net/http"
	"strconv"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/httpserver"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// TestAClientIsHeldToEachTimeBound: the server bounds the time a client has to send its request's header and the whole
// request, the time it has to take the answer, and the time its connection stays open idle, each as the limits give.
func TestAClientIsHeldToEachTimeBound(t *testing.T) {
	listener, _ := serving(t, http.HandlerFunc(func(http.ResponseWriter, *http.Request) {}), options(&counter{}))
	before := time.Now()
	client, server := listener.dial(t)
	send(t, client, "GET / HTTP/1.1\r\nHost: relay.example.org\r\n\r\n")
	if got := answer(t, client, http.MethodGet); got.StatusCode != http.StatusOK {
		t.Fatalf("status %d, want 200", got.StatusCode)
	}
	for _, bound := range []struct {
		name  string
		write bool
		d     time.Duration
	}{{"the header's", false, time.Minute}, {"the whole request's", false, 2 * time.Minute},
		{"the answer's", true, 3 * time.Minute}, {"an idle connection's", false, 4 * time.Minute}} {
		t.Run(bound.name, func(t *testing.T) { server.waitForDeadline(t, bound.write, before, bound.d) })
	}
}

// TestASlowHeaderIsCutOffAtItsBound: a client that never ends its request's header is cut off at the header's bound,
// with no answer and before the handler runs, so it holds no more of the server than that.
func TestASlowHeaderIsCutOffAtItsBound(t *testing.T) {
	var served atomic.Bool
	listener, _ := serving(t, http.HandlerFunc(func(http.ResponseWriter, *http.Request) { served.Store(true) }),
		options(&counter{}))
	before := time.Now()
	client, server := listener.dial(t)
	send(t, client, "PUT /upload HTTP/1.1\r\nHost: relay.example.org\r\nX-Sent-Slowly: ")
	server.waitForDeadline(t, false, before, time.Minute)
	server.expire()
	_ = client.SetReadDeadline(time.Now().Add(waitLimit))
	if got, err := io.ReadAll(client); len(got) != 0 || err != nil {
		t.Errorf("the server answered %q (%v), want nothing and the connection closed", got, err)
	}
	if served.Load() {
		t.Error("a request whose header never ended reached the handler")
	}
}

// TestAHeaderPastItsBoundIsRefused: a request whose header holds more than the limits' bytes, and the slack net/http
// reads past them, is refused with 431 before the handler runs.
func TestAHeaderPastItsBoundIsRefused(t *testing.T) {
	var served atomic.Bool
	listener, _ := serving(t, http.HandlerFunc(func(http.ResponseWriter, *http.Request) { served.Store(true) }),
		options(&counter{}))
	client, _ := listener.dial(t)
	go func() {
		_, _ = client.Write([]byte("GET / HTTP/1.1\r\nHost: relay.example.org\r\nX-Long: " +
			strings.Repeat("a", 8<<10) + "\r\n\r\n"))
	}()
	if got := answer(t, client, http.MethodGet); got.StatusCode != http.StatusRequestHeaderFieldsTooLarge {
		t.Errorf("status %d, want 431", got.StatusCode)
	}
	if served.Load() {
		t.Error("a request whose header was too long reached the handler")
	}
}

// TestNoBodyIsReadPastItsBound: whatever a route bounds of its own, a handler reads no request's body past the
// server's bound: a body of that many bytes reads whole, and one a byte longer stops there.
func TestNoBodyIsReadPastItsBound(t *testing.T) {
	read := make(chan error, 1)
	listener, _ := serving(t, http.HandlerFunc(func(_ http.ResponseWriter, r *http.Request) {
		_, err := io.Copy(io.Discard, r.Body)
		read <- err
	}), options(&counter{}))
	for _, size := range []int{16, 17} {
		client, _ := listener.dial(t)
		send(t, client, "PUT /upload HTTP/1.1\r\nHost: relay.example.org\r\nContent-Length: "+
			strconv.Itoa(size)+"\r\n\r\n"+strings.Repeat("b", size))
		err := <-read
		answer(t, client, http.MethodPut)
		tooLarge, isTooLarge := errors.AsType[*http.MaxBytesError](err)
		switch {
		case size == 16 && err != nil:
			t.Errorf("a body of 16 bytes: %v, want it read whole", err)
		case size == 17 && (!isTooLarge || tooLarge.Limit != 16):
			t.Errorf("a body of 17 bytes: %v, want it cut off at 16", err)
		}
	}
}

// TestTheErrorLogIsCountedNotWritten: the server's own error log, whose lines name a client's address, writes nothing:
// each line is counted. Here a handler that panics makes one.
func TestTheErrorLogIsCountedNotWritten(t *testing.T) {
	var counted counter
	listener, _ := serving(t, http.HandlerFunc(func(http.ResponseWriter, *http.Request) {
		panic("a handler's fault")
	}), options(&counted))
	client, _ := listener.dial(t)
	send(t, client, "GET / HTTP/1.1\r\nHost: relay.example.org\r\n\r\n")
	_ = client.SetReadDeadline(time.Now().Add(waitLimit))
	if got, err := io.ReadAll(client); len(got) != 0 || err != nil {
		t.Fatalf("the server answered %q (%v), want the connection closed", got, err)
	}
	if counted.count() != 1 {
		t.Errorf("counted %d lines, want 1", counted.count())
	}
}

// TestABoundOfZeroServesNothing: Serve refuses options that leave a bound at zero, which net/http reads as none, or
// a body's bound below zero, naming the bound; it serves nothing, and closes the listener, as it does once it stops.
func TestABoundOfZeroServesNothing(t *testing.T) {
	for _, test := range []struct {
		bound string
		edit  func(o *httpserver.Options)
	}{
		{"readHeader", func(o *httpserver.Options) { o.Limits.ReadHeader = 0 }},
		{"read", func(o *httpserver.Options) { o.Limits.Read = 0 }},
		{"write", func(o *httpserver.Options) { o.Limits.Write = 0 }},
		{"idle", func(o *httpserver.Options) { o.Limits.Idle = 0 }},
		{"headerBytes", func(o *httpserver.Options) { o.Limits.HeaderBytes = 0 }},
		{"bodyBytes", func(o *httpserver.Options) { o.BodyBytes = -1 }},
	} {
		t.Run(test.bound, func(t *testing.T) {
			o := options(&counter{})
			test.edit(&o)
			listener := newPipeListener()
			err := httpserver.Serve(context.Background(), listener, http.NotFoundHandler(), o)
			if !errors.Is(err, httpserver.ErrUnbounded) || !strings.HasSuffix(err.Error(), ": "+test.bound) {
				t.Errorf("Serve = %v, want ErrUnbounded naming %s", err, test.bound)
			}
			if !listener.isClosed() {
				t.Error("the listener is still open")
			}
		})
	}
}

// TestNoBodyIsABound: a server whose requests carry no body reads none: a bound of zero bytes on the body is one.
func TestNoBodyIsABound(t *testing.T) {
	read := make(chan error, 1)
	o := options(&counter{})
	o.BodyBytes = 0
	listener, _ := serving(t, http.HandlerFunc(func(_ http.ResponseWriter, r *http.Request) {
		_, err := io.Copy(io.Discard, r.Body)
		read <- err
	}), o)
	client, _ := listener.dial(t)
	send(t, client, "PUT /upload HTTP/1.1\r\nHost: relay.example.org\r\nContent-Length: 1\r\n\r\nb")
	err := <-read
	answer(t, client, http.MethodPut)
	if tooLarge, isTooLarge := errors.AsType[*http.MaxBytesError](err); !isTooLarge || tooLarge.Limit != 0 {
		t.Errorf("a body of one byte: %v, want it refused", err)
	}
}

// TestARequestRunningAsTheServerStopsIsAnswered: once its context ends, the server takes no more requests, lets the one
// it's answering finish, its context still open, and only then returns, with nil.
func TestARequestRunningAsTheServerStopsIsAnswered(t *testing.T) {
	started, release := make(chan struct{}), make(chan struct{})
	var finished atomic.Bool
	var contextEnded atomic.Bool
	listener, stop := serving(t, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		close(started)
		<-release
		contextEnded.Store(r.Context().Err() != nil)
		_, _ = io.WriteString(w, "done")
		finished.Store(true)
	}), options(&counter{}))
	client, _ := listener.dial(t)
	send(t, client, "GET / HTTP/1.1\r\nHost: relay.example.org\r\n\r\n")
	<-started
	stopped := make(chan error, 1)
	go func() { stopped <- stop() }()
	answered := make(chan *http.Response, 1)
	go func() {
		response, err := http.ReadResponse(bufio.NewReader(client), &http.Request{Method: http.MethodGet})
		if err != nil {
			t.Errorf("no answer: %v", err)
		}
		answered <- response
	}()
	close(release)
	if response := <-answered; response != nil {
		body, _ := io.ReadAll(response.Body)
		if response.StatusCode != http.StatusOK || string(body) != "done" {
			t.Errorf("answered %d %q, want 200 and the handler's answer", response.StatusCode, body)
		}
	}
	if err := <-stopped; err != nil {
		t.Errorf("Serve = %v, want nil once its context ended", err)
	}
	if !finished.Load() {
		t.Error("Serve returned before the request it was answering finished")
	}
	if contextEnded.Load() {
		t.Error("the request's context ended as the server stopped: it runs on to its end")
	}
}

// TestARequestPastTheWaitIsCut: a request still running once the server's wait has passed is cut off: its connection
// closes, with no answer, and its context ends.
func TestARequestPastTheWaitIsCut(t *testing.T) {
	started, ended := make(chan struct{}), make(chan struct{})
	o := options(&counter{})
	o.ShutdownWait = time.Millisecond
	listener, stop := serving(t, http.HandlerFunc(func(_ http.ResponseWriter, r *http.Request) {
		close(started)
		<-r.Context().Done()
		close(ended)
	}), o)
	client, _ := listener.dial(t)
	send(t, client, "GET / HTTP/1.1\r\nHost: relay.example.org\r\n\r\n")
	<-started
	if err := stop(); err != nil {
		t.Errorf("Serve = %v, want nil once its context ended", err)
	}
	_ = client.SetReadDeadline(time.Now().Add(waitLimit))
	if got, err := io.ReadAll(client); len(got) != 0 || err != nil {
		t.Errorf("the server answered %q (%v), want the connection closed", got, err)
	}
	select {
	case <-ended:
	case <-time.After(waitLimit):
		t.Error("the request's context never ended")
	}
}

// TestAnUpgradingServerEndsTheConnectionsItsHandlersTook: net/http neither waits for nor ends a connection a handler
// takes over, as a WebSocket's handshake does; on a server whose routes upgrade, each request's context ends with the
// server's, so the handler closes the connection it took.
func TestAnUpgradingServerEndsTheConnectionsItsHandlersTook(t *testing.T) {
	taken := make(chan struct{})
	o := options(&counter{})
	o.Upgrades = true
	listener, stop := serving(t, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		conn, buffered, err := http.NewResponseController(w).Hijack()
		if err != nil {
			t.Errorf("Hijack: %v", err)
			return
		}
		defer conn.Close()
		close(taken)
		<-r.Context().Done()
		_, _ = buffered.WriteString("going away")
		_ = buffered.Flush()
	}), o)
	client, _ := listener.dial(t)
	send(t, client, "GET / HTTP/1.1\r\nHost: relay.example.org\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n\r\n")
	<-taken
	said := make(chan string, 1)
	go func() {
		_ = client.SetReadDeadline(time.Now().Add(waitLimit))
		got, _ := io.ReadAll(client)
		said <- string(got)
	}()
	if err := stop(); err != nil {
		t.Errorf("Serve = %v, want nil once its context ended", err)
	}
	if got := <-said; got != "going away" {
		t.Errorf("the connection the handler took said %q, want its close", got)
	}
}

// TestOptionsStarReachesTheHandler: the server answers no request itself: an OPTIONS * goes to the handler, as every
// other request does, rather than net/http's own answer.
func TestOptionsStarReachesTheHandler(t *testing.T) {
	listener, _ := serving(t, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method == http.MethodOptions && r.RequestURI == "*" {
			w.WriteHeader(http.StatusNoContent)
		}
	}), options(&counter{}))
	client, _ := listener.dial(t)
	send(t, client, "OPTIONS * HTTP/1.1\r\nHost: relay.example.org\r\n\r\n")
	if got := answer(t, client, http.MethodOptions); got.StatusCode != http.StatusNoContent {
		t.Errorf("status %d, want the handler's 204", got.StatusCode)
	}
}

// failingListener is a listener whose every Accept fails for good.
type failingListener struct{ pipeListener }

func (l *failingListener) Accept() (net.Conn, error) {
	return nil, errors.New("the listener failed")
}

// TestAListenerThatFailsStopsTheServer: Serve returns the error a listener fails with, which isn't a stop.
func TestAListenerThatFailsStopsTheServer(t *testing.T) {
	listener := &failingListener{pipeListener: *newPipeListener()}
	err := httpserver.Serve(context.Background(), listener, http.NotFoundHandler(), options(&counter{}))
	if err == nil || err.Error() != "the listener failed" {
		t.Errorf("Serve = %v, want the listener's error", err)
	}
}

// TestLimitsRefuseABoundOfZero: a configuration's limits are refused, each at its path, where one is zero; limits
// above zero pass.
func TestLimitsRefuseABoundOfZero(t *testing.T) {
	var none strict.Collector
	limits().Check("$.limits", &none)
	if err := none.Err(); err != nil {
		t.Errorf("limits above zero are refused: %v", err)
	}
	for _, test := range []struct {
		key  string
		edit func(l *httpserver.Limits)
	}{
		{"readHeader", func(l *httpserver.Limits) { l.ReadHeader = 0 }},
		{"read", func(l *httpserver.Limits) { l.Read = 0 }},
		{"write", func(l *httpserver.Limits) { l.Write = config.Duration(0) }},
		{"idle", func(l *httpserver.Limits) { l.Idle = 0 }},
		{"headerBytes", func(l *httpserver.Limits) { l.HeaderBytes = 0 }},
	} {
		t.Run(test.key, func(t *testing.T) {
			l := limits()
			test.edit(&l)
			var refusals strict.Collector
			l.Check("$.limits", &refusals)
			got, isRefusal := errors.AsType[strict.Errors](refusals.Err())
			if !isRefusal || len(got) != 1 || got[0].Path != "$.limits."+test.key ||
				got[0].Problem != httpserver.Unbounded {
				t.Errorf("refused %v, want %q at $.limits.%s", refusals.Err(), httpserver.Unbounded, test.key)
			}
		})
	}
}
