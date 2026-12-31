package httpserver_test

import (
	"bufio"
	"context"
	"net"
	"net/http"
	"slices"
	"sync"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/httpserver"
)

// waitLimit is the longest a test waits for the server to do what it waits for, before it fails: never a wait for a
// bound to pass, which the tests' connections let them see without one.
const waitLimit = 10 * time.Second

// limits are bounds each a different length, so a deadline the server sets tells which bound it is.
func limits() httpserver.Limits {
	return httpserver.Limits{ReadHeader: config.Duration(time.Minute), Read: config.Duration(2 * time.Minute),
		Write: config.Duration(3 * time.Minute), Idle: config.Duration(4 * time.Minute), HeaderBytes: 1 << 10}
}

// options serve within limits, read no body past 16 bytes, wait a minute for the requests running as the server stops,
// and count the error log's lines in counted.
func options(counted *counter) httpserver.Options {
	return httpserver.Options{Limits: limits(), BodyBytes: 16, ShutdownWait: time.Minute, Errors: counted.add}
}

// counter counts the lines a server's error log is given.
type counter struct {
	lock  sync.Mutex
	lines int
}

func (c *counter) add() {
	c.lock.Lock()
	defer c.lock.Unlock()
	c.lines++
}

func (c *counter) count() int {
	c.lock.Lock()
	defer c.lock.Unlock()
	return c.lines
}

// pipeListener is a listener whose connections are pipes the test dials: no network, and each server end records
// the deadlines the server sets on it, so a test sees each bound without waiting for one to pass.
type pipeListener struct {
	conns  chan net.Conn
	closed chan struct{}
	once   sync.Once
}

func newPipeListener() *pipeListener {
	return &pipeListener{conns: make(chan net.Conn), closed: make(chan struct{})}
}

// dial opens a connection to the server, and gives the client's end and the server's.
func (l *pipeListener) dial(t *testing.T) (net.Conn, *recordingConn) {
	t.Helper()
	client, server := net.Pipe()
	recorded := &recordingConn{Conn: server, changed: make(chan struct{}, 1)}
	t.Cleanup(func() { _ = client.Close() })
	select {
	case l.conns <- recorded:
	case <-time.After(waitLimit):
		t.Fatal("the server took no connection")
	}
	return client, recorded
}

func (l *pipeListener) Accept() (net.Conn, error) {
	select {
	case conn := <-l.conns:
		return conn, nil
	case <-l.closed:
		return nil, net.ErrClosed
	}
}

func (l *pipeListener) Close() error {
	l.once.Do(func() { close(l.closed) })
	return nil
}

// isClosed reports whether the listener is closed.
func (l *pipeListener) isClosed() bool {
	select {
	case <-l.closed:
		return true
	default:
		return false
	}
}

func (l *pipeListener) Addr() net.Addr {
	return &net.TCPAddr{IP: net.IPv4(192, 0, 2, 80), Port: 443}
}

// recordingConn is the server's end of a pipe, recording each deadline the server sets on it.
type recordingConn struct {
	net.Conn
	lock    sync.Mutex
	reads   []time.Time
	writes  []time.Time
	changed chan struct{} // receives once a deadline is set, if it holds nothing already
}

func (c *recordingConn) SetDeadline(t time.Time) error {
	c.record(t, true, true)
	return c.Conn.SetDeadline(t)
}

func (c *recordingConn) SetReadDeadline(t time.Time) error {
	c.record(t, true, false)
	return c.Conn.SetReadDeadline(t)
}

func (c *recordingConn) SetWriteDeadline(t time.Time) error {
	c.record(t, false, true)
	return c.Conn.SetWriteDeadline(t)
}

func (c *recordingConn) record(t time.Time, read, write bool) {
	c.lock.Lock()
	if read {
		c.reads = append(c.reads, t)
	}
	if write {
		c.writes = append(c.writes, t)
	}
	c.lock.Unlock()
	select {
	case c.changed <- struct{}{}:
	default:
	}
}

// waitForDeadline waits until the server has set a read deadline, or a write deadline when write, d after a time from
// since to now, and fails the test when none comes.
func (c *recordingConn) waitForDeadline(t *testing.T, write bool, since time.Time, d time.Duration) {
	t.Helper()
	giveUp := time.After(waitLimit)
	for {
		c.lock.Lock()
		set := c.reads
		if write {
			set = c.writes
		}
		set = slices.Clone(set)
		c.lock.Unlock()
		now := time.Now()
		if slices.ContainsFunc(set, func(deadline time.Time) bool {
			return !deadline.Before(since.Add(d)) && !deadline.After(now.Add(d))
		}) {
			return
		}
		select {
		case <-c.changed:
		case <-giveUp:
			t.Fatalf("no deadline %v after the request; the server set %v", d, set)
		}
	}
}

// expire ends the read the server waits on, as its deadline passing would.
func (c *recordingConn) expire() {
	_ = c.Conn.SetReadDeadline(time.Now())
}

// serving serves handler on a pipe listener with o until the test ends, and gives the listener and what stops the
// server, which then gives what Serve returned.
func serving(t *testing.T, handler http.Handler, o httpserver.Options) (*pipeListener, func() error) {
	t.Helper()
	listener := newPipeListener()
	ctx, cancel := context.WithCancel(context.Background())
	returned := make(chan error, 1)
	go func() { returned <- httpserver.Serve(ctx, listener, handler, o) }()
	stop := sync.OnceValue(func() error {
		cancel()
		select {
		case err := <-returned:
			return err
		case <-time.After(waitLimit):
			t.Error("the server didn't stop once its context ended")
			return nil
		}
	})
	t.Cleanup(func() { _ = stop() })
	return listener, stop
}

// send writes a request's text to conn, failing the test when it can't.
func send(t *testing.T, conn net.Conn, request string) {
	t.Helper()
	if _, err := conn.Write([]byte(request)); err != nil {
		t.Fatal(err)
	}
}

// answer reads the response to a request with method from conn, failing the test when there's none.
func answer(t *testing.T, conn net.Conn, method string) *http.Response {
	t.Helper()
	response, err := http.ReadResponse(bufio.NewReader(conn), &http.Request{Method: method})
	if err != nil {
		t.Fatalf("no answer: %v", err)
	}
	t.Cleanup(func() { _ = response.Body.Close() })
	return response
}
