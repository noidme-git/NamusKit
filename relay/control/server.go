package control

import (
	"context"
	"errors"
	"io/fs"
	"net"
	"os"
	"path/filepath"
	"sync"
	"syscall"
	"time"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// Mux routes each op a control socket takes to the seam that does it. An op whose seam is nil is refused with
// UnknownOp, as is an op the protocol doesn't have, so a service routes only the ops it does: a search index
// evicts, reconciles and reports its health, and a blob server deletes, quarantines and reports its health. Its zero
// value refuses every op.
type Mux struct {
	// Evicter does evict.
	Evicter contract.Evicter
	// BlobRemover does delete-blob and quarantine.
	BlobRemover contract.BlobRemover
	// Reconciler does reconcile.
	Reconciler contract.Reconciler
	// HealthReporter does health.
	HealthReporter contract.HealthReporter
}

// routes reports whether the mux gives the seam that does op.
func (m Mux) routes(op string) bool {
	switch op {
	case opEvict:
		return m.Evicter != nil
	case opDeleteBlob, opQuarantine:
		return m.BlobRemover != nil
	case opReconcile:
		return m.Reconciler != nil
	case opHealth:
		return m.HealthReporter != nil
	}
	return false
}

// respond reads line as a request and answers it: once the request is read whole and passes its checks, with the
// seam that does its op, on ctx.
func (m Mux) respond(ctx context.Context, line []byte) response {
	var r request
	if err := strict.DecodeFile(line, &r); err != nil {
		return refusal(err)
	}
	if r.V != Version {
		return refusal(strict.Errors{{Path: "$.v", Problem: UnsupportedVersion}})
	}
	if !m.routes(r.Op) {
		return refusal(UnknownOp)
	}
	if err := r.check(); err != nil {
		return refusal(err)
	}
	switch r.Op {
	case opEvict:
		return done(m.Evicter.Evict(ctx, r.Eviction))
	case opDeleteBlob:
		return done(m.BlobRemover.DeleteBlob(ctx, r.Hash))
	case opQuarantine:
		return done(m.BlobRemover.Quarantine(ctx, r.Hash))
	case opReconcile:
		return done(m.Reconciler.Reconcile(ctx))
	}
	health, err := m.HealthReporter.Health(ctx)
	if err == nil && health.Validate() != nil {
		err = Failed
	}
	if err != nil {
		return done(err)
	}
	return response{V: Version, OK: true, Health: &health}
}

// refusal is the answer that refuses a request: err's text, as a strict.Errors or a problem gives it.
func refusal(err error) response {
	return response{V: Version, Error: err.Error()}
}

// done is the answer to a request a seam did, or didn't: OK; the problem the seam gave, when it gave one; or Failed.
func done(err error) response {
	if err == nil {
		return response{V: Version, OK: true}
	}
	if problem, isProblem := errors.AsType[strict.Problem](err); isProblem && problem != "" {
		return response{V: Version, Error: string(problem)}
	}
	return response{V: Version, Error: string(Failed)}
}

// DefaultTimeout is how long a connection may take to send its request, and then to take its answer, unless the
// Options say otherwise.
const DefaultTimeout = 10 * time.Second

// Options tune a server.
type Options struct {
	// After times a connection's waits: it returns a channel that receives once d has passed, as time.After does on
	// the system's clock, which nil means. A test gives a manual clock's.
	After func(d time.Duration) <-chan time.Time
	// Timeout is how long a connection may take to send its request, and then to take its answer, before the server
	// drops it; zero or less means DefaultTimeout. The service's own work isn't timed: a client that won't wait for
	// it as long gives up on its own.
	Timeout time.Duration
}

// Server answers on a control socket, with its Mux. Several goroutines may use it at once.
type Server struct {
	listener *net.UnixListener
	mux      Mux
	after    func(d time.Duration) <-chan time.Time
	timeout  time.Duration
}

// Listen makes the control socket at path, a Unix socket's path that fits the system's limit (about a hundred
// bytes), and returns the server that answers on it with mux; until Serve runs, connections wait. It makes path's
// folder, and any it's in, with mode 0700 when there's none, and refuses with OpenFolder a folder that others than
// its owner may use, or a link in its place, and with ForeignOwner one that another user than the program's owns.
// It replaces a socket at path that no server answers on, as a server that stopped without closing leaves; and
// refuses with InUse one that a server answers on, and with NotASocket a file that isn't a socket, which it leaves.
// The socket it makes is its owner's alone (mode 0600). Close the server, or end Serve's context, when done.
func Listen(path string, mux Mux, opts Options) (*Server, error) {
	return listen(path, mux, opts, os.Geteuid())
}

// listen is Listen, with the folder owner's, a user's ID, alone.
func listen(path string, mux Mux, opts Options, owner int) (*Server, error) {
	listener, err := listenSocket(path, owner)
	if err != nil {
		return nil, err
	}
	s := &Server{listener: listener, mux: mux, after: opts.After, timeout: opts.Timeout}
	if s.after == nil {
		s.after = time.After
	}
	if s.timeout <= 0 {
		s.timeout = DefaultTimeout
	}
	return s, nil
}

// ListenSocket makes the socket at path, as Listen makes a server's, and returns its listener, for a service that
// speaks a protocol of its own over a socket only its owner may use. It makes path's folder, and any it's in, with
// mode 0700 when there's none, and refuses with OpenFolder a folder that others than its owner may use, or a link in
// its place, and with ForeignOwner one that another user than the program's owns. It replaces a socket at path that
// no server answers on, and refuses with InUse one that a server answers on, and with NotASocket a file that isn't a
// socket, which it leaves. The socket it makes is its owner's alone (mode 0600). Closing the listener removes the
// socket.
func ListenSocket(path string) (*net.UnixListener, error) {
	return listenSocket(path, os.Geteuid())
}

// listenSocket is ListenSocket, with the folder owner's, a user's ID, alone.
func listenSocket(path string, owner int) (*net.UnixListener, error) {
	folder := filepath.Dir(path)
	if err := os.MkdirAll(folder, 0o700); err != nil {
		return nil, err
	}
	if err := checkFolder(folder, owner); err != nil {
		return nil, err
	}
	if err := clearLeftover(path); err != nil {
		return nil, err
	}
	listener, err := net.ListenUnix("unix", &net.UnixAddr{Name: path, Net: "unix"})
	if err != nil {
		return nil, err
	}
	if err := os.Chmod(path, 0o600); err != nil {
		_ = listener.Close()
		return nil, err
	}
	return listener, nil
}

// checkFolder returns OpenFolder for a socket's folder that isn't a folder, as a link isn't, or that others than
// its owner may use: any mode bit beyond the owner's; and ForeignOwner for one that owner, a user's ID, doesn't own.
func checkFolder(folder string, owner int) error {
	info, err := os.Lstat(folder)
	if err != nil {
		return err
	}
	if !info.IsDir() || info.Mode().Perm()&0o077 != 0 {
		return OpenFolder
	}
	return checkOwner(info, owner)
}

// checkSocket returns NotASocket for a file at path that isn't a socket, OpenSocket for a socket that others than
// its owner may use, and ForeignOwner for one that owner, a user's ID, doesn't own.
func checkSocket(path string, owner int) error {
	info, err := os.Lstat(path)
	switch {
	case err != nil:
		return err
	case info.Mode().Type() != fs.ModeSocket:
		return NotASocket
	case info.Mode().Perm()&0o077 != 0:
		return OpenSocket
	}
	return checkOwner(info, owner)
}

// checkOwner returns ForeignOwner for a file that owner, a user's ID, doesn't own, or whose owner the system doesn't
// give. The modes keep a socket and its folder to their owner; this keeps them to the program's own user, so a socket
// another user made, in a folder that user made, never stands in for a service, even to a program that runs as root.
func checkOwner(info fs.FileInfo, owner int) error {
	if stat, given := info.Sys().(*syscall.Stat_t); !given || int64(stat.Uid) != int64(owner) {
		return ForeignOwner
	}
	return nil
}

// clearLeftover removes a socket at path that no server answers on. It returns InUse for one a server answers on,
// and NotASocket for a file that isn't a socket, which it leaves.
func clearLeftover(path string) error {
	info, err := os.Lstat(path)
	switch {
	case errors.Is(err, fs.ErrNotExist):
		return nil
	case err != nil:
		return err
	case info.Mode().Type() != fs.ModeSocket:
		return NotASocket
	}
	if conn, err := net.Dial("unix", path); err == nil {
		_ = conn.Close()
		return InUse
	}
	return os.Remove(path)
}

// Serve answers each connection to the socket, on a goroutine of its own, until ctx ends or Close is called. Then it
// closes the socket, which removes it, waits for the connections it took to end, and returns nil. Once ctx ends, it
// drops every connection, and the seams' work sees its context end. It returns the socket's error when the socket
// fails otherwise. Call it once.
func (s *Server) Serve(ctx context.Context) error {
	stop := context.AfterFunc(ctx, func() { _ = s.listener.Close() })
	defer stop()
	var connections sync.WaitGroup
	defer connections.Wait()
	for {
		conn, err := s.listener.Accept()
		if errors.Is(err, net.ErrClosed) {
			return nil
		}
		if err != nil {
			_ = s.listener.Close()
			return err
		}
		connections.Go(func() { s.serveConn(ctx, conn) })
	}
}

// Close closes the socket, which removes it, so Serve takes no more connections and returns once those it took have
// ended. Closing a server again is no error.
func (s *Server) Close() error {
	if err := s.listener.Close(); err != nil && !errors.Is(err, net.ErrClosed) {
		return err
	}
	return nil
}

// serveConn reads the connection's request and writes the answer, each within the timeout, then closes it. A
// connection that sends no whole line in time, or that ends before its newline, gets no answer.
func (s *Server) serveConn(ctx context.Context, conn net.Conn) {
	defer conn.Close()
	stop := context.AfterFunc(ctx, func() { _ = conn.Close() })
	defer stop()
	var line []byte
	var err error
	s.within(conn, func() { line, err = readLine(conn) })
	var answer response
	switch {
	case errors.Is(err, TooLong):
		answer = refusal(TooLong)
	case err != nil:
		return
	default:
		answer = s.mux.respond(ctx, line)
	}
	data, err := encodeLine(answer)
	if err != nil {
		data, _ = encodeLine(response{V: Version, Error: string(Failed)})
	}
	s.within(conn, func() { _, _ = conn.Write(data) })
}

// within runs work, and drops the connection when the timeout passes first, which ends work's reads and writes.
func (s *Server) within(conn net.Conn, work func()) {
	done := make(chan struct{})
	expired := s.after(s.timeout)
	go func() {
		select {
		case <-expired:
			_ = conn.Close()
		case <-done:
		}
	}()
	work()
	close(done)
}
