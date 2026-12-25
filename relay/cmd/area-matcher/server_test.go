package main

import (
	"bytes"
	"context"
	"net"
	"net/http"
	"os"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
)

// slowConn is a client's connection that sends the start of a request's header and then nothing, until the test lets
// the server's read deadline pass. It reports each read deadline the server sets.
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

func (c *slowConn) LocalAddr() net.Addr { return &net.TCPAddr{IP: net.IPv4(192, 0, 2, 80), Port: 8091} }
func (c *slowConn) RemoteAddr() net.Addr {
	return &net.TCPAddr{IP: net.IPv4(192, 0, 2, 1), Port: 41000}
}

func (c *slowConn) SetDeadline(t time.Time) error { return c.SetReadDeadline(t) }

func (c *slowConn) SetReadDeadline(t time.Time) error {
	c.deadlines <- t
	return nil
}

func (c *slowConn) SetWriteDeadline(time.Time) error { return nil }

// oneConnListener hands the server the one connection the test gives it, then waits until it's closed.
type oneConnListener struct {
	conns  chan net.Conn
	closed chan struct{}
	once   sync.Once
}

func newOneConnListener(conn net.Conn) *oneConnListener {
	l := &oneConnListener{conns: make(chan net.Conn, 1), closed: make(chan struct{})}
	l.conns <- conn
	return l
}

func (l *oneConnListener) Accept() (net.Conn, error) {
	select {
	case conn := <-l.conns:
		return conn, nil
	case <-l.closed:
		return nil, net.ErrClosed
	}
}

func (l *oneConnListener) Close() error {
	l.once.Do(func() { close(l.closed) })
	return nil
}

func (l *oneConnListener) Addr() net.Addr {
	return &net.TCPAddr{IP: net.IPv4(192, 0, 2, 80), Port: 8091}
}

// TestServerCutsOffASlowHeader: a client that sends its request's header too slowly is cut off at the header's
// deadline, with no answer and before the API runs, so it holds no more of the server than that; and the server stops
// once its context ends.
func TestServerCutsOffASlowHeader(t *testing.T) {
	var served atomic.Bool
	handler := http.HandlerFunc(func(http.ResponseWriter, *http.Request) { served.Store(true) })
	limits := serverLimits{ReadHeader: config.Duration(5 * time.Second), Read: config.Duration(time.Minute),
		Write: config.Duration(time.Minute), Idle: config.Duration(time.Minute), HeaderBytes: 4096}
	conn := newSlowConn("PUT /watch/v1/saved-1 HTTP/1.1\r\nHost: relay.example.org\r\nAuthorization: Nostr ")
	ctx, stop := context.WithCancel(context.Background())
	done := make(chan error, 1)
	go func() { done <- serve(ctx, newOneConnListener(conn), handler, limits, func() {}) }()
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
	stop()
	select {
	case err := <-done:
		if err != nil {
			t.Errorf("serve: %v, want nil once its context ended", err)
		}
	case <-time.After(10 * time.Second):
		t.Fatal("the server didn't stop once its context ended")
	}
	if served.Load() {
		t.Error("a request whose header never ended reached the API")
	}
	conn.lock.Lock()
	defer conn.lock.Unlock()
	if conn.written.Len() != 0 {
		t.Errorf("the server answered %d bytes, want none", conn.written.Len())
	}
}

// TestServerTakesItsLimits: the server keeps the configuration's limits, answers no OPTIONS * itself, and its error
// log, whose lines name clients' addresses, only counts them.
func TestServerTakesItsLimits(t *testing.T) {
	counted := 0
	server := newHTTPServer(http.NotFoundHandler(), serverLimits{ReadHeader: config.Duration(time.Second),
		Read: config.Duration(time.Minute), Write: config.Duration(2 * time.Minute),
		Idle: config.Duration(3 * time.Minute), HeaderBytes: 4096}, func() { counted++ })
	if server.ReadHeaderTimeout != time.Second || server.ReadTimeout != time.Minute ||
		server.WriteTimeout != 2*time.Minute || server.IdleTimeout != 3*time.Minute || server.MaxHeaderBytes != 4096 ||
		!server.DisableGeneralOptionsHandler {
		t.Errorf("the server's limits are %v, %v, %v, %v and %d, want the configuration's", server.ReadHeaderTimeout,
			server.ReadTimeout, server.WriteTimeout, server.IdleTimeout, server.MaxHeaderBytes)
	}
	server.ErrorLog.Printf("http: TLS handshake error from 192.0.2.1:41000: EOF")
	if counted != 1 {
		t.Errorf("the error log counted %d lines, want 1", counted)
	}
}
