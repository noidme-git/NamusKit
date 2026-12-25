package main

import (
	"bytes"
	"context"
	"errors"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/blob"
	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// slowConn is a client's connection that sends the start of a request's header and then nothing, until the test
// lets the server's read deadline pass. It reports each read deadline the server sets.
type slowConn struct {
	header    []byte
	deadlines chan time.Time
	expired   chan struct{}
	closed    chan struct{}
	closeOnce sync.Once

	lock    sync.Mutex
	sent    bool
	written bytes.Buffer
}

func newSlowConn(header string) *slowConn {
	return &slowConn{header: []byte(header), deadlines: make(chan time.Time, 16), expired: make(chan struct{}),
		closed: make(chan struct{})}
}

// Read gives the header's start once, then waits until the deadline passes, as the test says, or the connection
// closes.
func (c *slowConn) Read(p []byte) (int, error) {
	c.lock.Lock()
	if !c.sent {
		c.sent = true
		c.lock.Unlock()
		return copy(p, c.header), nil
	}
	c.lock.Unlock()
	select {
	case <-c.expired:
		return 0, os.ErrDeadlineExceeded
	case <-c.closed:
		return 0, net.ErrClosed
	}
}

func (c *slowConn) Write(p []byte) (int, error) {
	c.lock.Lock()
	defer c.lock.Unlock()
	return c.written.Write(p)
}

func (c *slowConn) Close() error {
	c.closeOnce.Do(func() { close(c.closed) })
	return nil
}

func (c *slowConn) LocalAddr() net.Addr {
	return &net.TCPAddr{IP: net.IPv4(192, 0, 2, 80), Port: 443}
}

func (c *slowConn) RemoteAddr() net.Addr {
	return &net.TCPAddr{IP: net.IPv4(192, 0, 2, 1), Port: 41000}
}

func (c *slowConn) SetDeadline(t time.Time) error {
	return c.SetReadDeadline(t)
}

func (c *slowConn) SetReadDeadline(t time.Time) error {
	c.deadlines <- t
	return nil
}

func (c *slowConn) SetWriteDeadline(time.Time) error {
	return nil
}

// listener hands the server the connections the test gives it.
type listener struct {
	conns  chan net.Conn
	closed chan struct{}
	once   sync.Once
}

func newListener(conns ...net.Conn) *listener {
	l := &listener{conns: make(chan net.Conn, len(conns)), closed: make(chan struct{})}
	for _, conn := range conns {
		l.conns <- conn
	}
	return l
}

func (l *listener) Accept() (net.Conn, error) {
	select {
	case conn := <-l.conns:
		return conn, nil
	case <-l.closed:
		return nil, net.ErrClosed
	}
}

func (l *listener) Close() error {
	l.once.Do(func() { close(l.closed) })
	return nil
}

func (l *listener) Addr() net.Addr {
	return &net.TCPAddr{IP: net.IPv4(192, 0, 2, 80), Port: 443}
}

// TestServerCutsOffASlowHeader: a client that sends its request's header too slowly is cut off at the server's
// header deadline, with no answer and before any handler runs, so it holds no more of the server than that.
func TestServerCutsOffASlowHeader(t *testing.T) {
	var served atomic.Bool
	handler := http.HandlerFunc(func(http.ResponseWriter, *http.Request) { served.Store(true) })
	server := newHTTPServer(handler, limitsConfig{ReadHeader: config.Duration(5 * time.Second)}, 1<<20, func() {})
	conn := newSlowConn("PUT /upload HTTP/1.1\r\nHost: " + host + "\r\nX-SHA-256: ")
	done := make(chan error, 1)
	go func() { done <- server.Serve(newListener(conn)) }()
	select {
	case deadline := <-conn.deadlines:
		if until := time.Until(deadline); until <= 0 || until > 5*time.Second {
			t.Fatalf("the header's deadline is %v away, want within the 5s limit", until)
		}
	case <-time.After(10 * time.Second):
		t.Fatal("the server set no deadline on the header")
	}
	close(conn.expired)
	select {
	case <-conn.closed:
	case <-time.After(10 * time.Second):
		t.Fatal("the server never cut the connection off")
	}
	if err := server.Close(); err != nil {
		t.Fatal(err)
	}
	if err := <-done; err != http.ErrServerClosed {
		t.Errorf("Serve: %v, want ErrServerClosed", err)
	}
	if served.Load() {
		t.Error("a request whose header never ended reached the handler")
	}
	conn.lock.Lock()
	defer conn.lock.Unlock()
	if conn.written.Len() != 0 {
		t.Errorf("the server answered %d bytes, want none", conn.written.Len())
	}
}

// TestServerTakesItsLimits: the limits a configuration gives are the server's, and those it leaves out are the
// defaults, so no deployment runs a server without them.
func TestServerTakesItsLimits(t *testing.T) {
	given := newHTTPServer(http.NotFoundHandler(), limitsConfig{ReadHeader: config.Duration(time.Second),
		Read: config.Duration(time.Minute), Write: config.Duration(2 * time.Minute),
		Idle: config.Duration(3 * time.Minute), HeaderBytes: 4096}, 1<<20, func() {})
	if given.ReadHeaderTimeout != time.Second || given.ReadTimeout != time.Minute ||
		given.WriteTimeout != 2*time.Minute || given.IdleTimeout != 3*time.Minute || given.MaxHeaderBytes != 4096 {
		t.Errorf("the server's limits are %v, %v, %v, %v and %d, want the configuration's", given.ReadHeaderTimeout,
			given.ReadTimeout, given.WriteTimeout, given.IdleTimeout, given.MaxHeaderBytes)
	}
	defaults := newHTTPServer(http.NotFoundHandler(), limitsConfig{}, 1<<20, func() {})
	if defaults.ReadHeaderTimeout <= 0 || defaults.ReadTimeout <= 0 || defaults.WriteTimeout <= 0 ||
		defaults.IdleTimeout <= 0 || defaults.MaxHeaderBytes <= 0 {
		t.Errorf("a configuration with no limits leaves the server without one: %+v", defaults)
	}
}

// TestServerReadsNoBodyPastTheMostARouteReads: whatever a route bounds of its own, the server reads no request's
// body past the most any of its routes reads: the largest blob any namespace takes, or a report and the byte that
// shows it's too long, whichever is more. So a route that reads its body whole holds no more of the server than
// that, and no route's own answer to a body too long changes.
func TestServerReadsNoBodyPastTheMostARouteReads(t *testing.T) {
	photos := spec{name: "photos", hosts: []string{host}, profile: publicImages()}
	sealed := spec{name: "sealed", hosts: []string{"sealed.example.com"}, profile: sealedTransit()}
	for _, test := range []struct {
		name  string
		specs []spec
		want  int64
	}{
		{"the largest blob a namespace takes", []spec{photos, sealed}, 1 << 20},
		{"a report and a byte, past every blob", []spec{sealed}, bloblife.MaxReportBytes + 1},
	} {
		t.Run(test.name, func(t *testing.T) {
			f := newFixtureOf(t, test.specs...)
			var list []blob.Namespace[*site]
			for _, sp := range f.spaces {
				list = append(list, blob.Namespace[*site]{Name: sp.name, Hosts: sp.hosts, Store: sp.root,
					Profile: sp.site})
			}
			if got := largestBody(list); got != test.want {
				t.Errorf("the most a route reads is %d bytes, want %d", got, test.want)
			}
		})
	}

	var read []error
	handler := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_, err := io.Copy(io.Discard, r.Body)
		read = append(read, err)
	})
	server := newHTTPServer(handler, limitsConfig{}, 16, func() {})
	for _, size := range []int{16, 17} {
		body := bytes.NewReader(make([]byte, size))
		server.Handler.ServeHTTP(httptest.NewRecorder(), httptest.NewRequest(http.MethodPut, "https://"+host+"/upload",
			body))
	}
	if len(read) != 2 {
		t.Fatalf("the handler read %d bodies, want 2", len(read))
	}
	tooLarge, isTooLarge := errors.AsType[*http.MaxBytesError](read[1])
	if read[0] != nil || !isTooLarge || tooLarge.Limit != 16 {
		t.Errorf("reading bodies of 16 and 17 bytes gave %v, want the first whole and the second cut off at 16", read)
	}
}

// countingReader counts the bytes read from it.
type countingReader struct {
	reader io.Reader
	read   int
}

func (c *countingReader) Read(p []byte) (int, error) {
	n, err := c.reader.Read(p)
	c.read += n
	return n, err
}

// TestReportReadsABoundedBody: a report's body is read up to bloblife.MaxReportBytes and a byte more, however much a
// client sends.
func TestReportReadsABoundedBody(t *testing.T) {
	f := newFixture(t, publicImages())
	body := &countingReader{reader: bytes.NewReader(make([]byte, 1<<20))}
	r := request(http.MethodPut, "/report", nil)
	r.Body, r.ContentLength = io.NopCloser(body), 1<<20
	wantRefusal(t, f.do(r), http.StatusBadRequest, nostr.CodeInvalid, "blob.report")
	if body.read > bloblife.MaxReportBytes+1 {
		t.Errorf("read %d bytes of the body, want at most %d", body.read, bloblife.MaxReportBytes+1)
	}
}

// TestLogsHoldCountsOnly: what the server writes to its log holds no key, address, hash or host: each namespace's
// hourly counts, and of the HTTP server's own errors, which name the client's address, only a count.
func TestLogsHoldCountsOnly(t *testing.T) {
	f := newFixture(t, publicImages())
	f.start()
	sp := f.only()
	data := photo(t, 40)
	hash := hashOf(data)
	if answer := f.upload(alice, data); answer.StatusCode != http.StatusCreated {
		t.Fatalf("upload answered %d, want 201", answer.StatusCode)
	}
	sp.site.safety.wait()
	f.do(request(http.MethodGet, "/"+hash+".jpg", nil))
	f.do(request(http.MethodGet, "/list/"+alice.PublicKey(), nil))
	f.upload(alice, []byte("not an image"))
	var httpErrors atomic.Int64
	server := newHTTPServer(f.handler, limitsConfig{}, 1<<20, func() { httpErrors.Add(1) })
	server.ErrorLog.Print("http: TLS handshake error from 192.0.2.1:41000: EOF")
	if httpErrors.Load() != 1 {
		t.Errorf("the HTTP server's error counted %d times, want once", httpErrors.Load())
	}
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	go sp.site.counts.Run(ctx)
	f.clock.waitFor(t)
	f.clock.Advance(time.Hour)
	f.clock.waitFor(t)
	lines := f.lines.all()
	if !slices.ContainsFunc(lines, func(line string) bool {
		return strings.HasPrefix(line, "blob-server.photos seconds=3600 served=1 uploaded=1 ")
	}) {
		t.Errorf("no hourly line of the namespace's counts in %q", lines)
	}
	for _, line := range lines {
		for _, secret := range []string{alice.PublicKey(), hash, "192.0.2.1", host} {
			if strings.Contains(line, secret) {
				t.Errorf("a log line holds a key, a hash, an address or a host: %q", line)
			}
		}
	}
}
