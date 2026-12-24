package control_test

import (
	"bufio"
	"context"
	"errors"
	"io"
	"io/fs"
	"net"
	"os"
	"path/filepath"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/contract/contracttest"
	"github.com/noidme-git/NamusKit/relay/control"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

func TestALeftoverSocketIsReplaced(t *testing.T) {
	path := filepath.Join(privateFolder(t), "search.sock")
	leftover, err := net.ListenUnix("unix", &net.UnixAddr{Name: path, Net: "unix"})
	if err != nil {
		t.Fatal(err)
	}
	leftover.SetUnlinkOnClose(false)
	if err := leftover.Close(); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Lstat(path); err != nil {
		t.Fatalf("the leftover socket isn't there: %v", err)
	}

	s := newService()
	serve(t, path, s.mux())
	if err := control.NewClient(path).Reconcile(t.Context()); err != nil {
		t.Errorf("reconcile on the new socket: %v", err)
	}
}

func TestASocketAServerAnswersOnIsKept(t *testing.T) {
	path := filepath.Join(privateFolder(t), "search.sock")
	s := newService()
	serve(t, path, s.mux())
	if _, err := control.Listen(path, control.Mux{}, control.Options{}); !errors.Is(err, control.InUse) {
		t.Errorf("listened on a socket in use: %v, want %q", err, control.InUse)
	}
	if err := control.NewClient(path).Reconcile(t.Context()); err != nil || s.reconciler.Runs() != 1 {
		t.Errorf("the first server stopped answering: %v", err)
	}
}

func TestAFileThatIsntASocketIsKept(t *testing.T) {
	path := filepath.Join(privateFolder(t), "search.sock")
	if err := os.WriteFile(path, []byte("an operator's notes"), 0o600); err != nil {
		t.Fatal(err)
	}
	if _, err := control.Listen(path, control.Mux{}, control.Options{}); !errors.Is(err, control.NotASocket) {
		t.Errorf("listened in a file's place: %v, want %q", err, control.NotASocket)
	}
	if kept, err := os.ReadFile(path); err != nil || string(kept) != "an operator's notes" {
		t.Errorf("the file is now %q, %v", kept, err)
	}
}

func TestServeStopsWhenItsContextEnds(t *testing.T) {
	s := newService()
	started, release := make(chan struct{}), make(chan struct{})
	s.reconciler.Answer = func(int) error {
		close(started)
		<-release
		return nil
	}
	path := filepath.Join(privateFolder(t), "search.sock")
	server, err := control.Listen(path, s.mux(), control.Options{})
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(t.Context())
	served := make(chan error, 1)
	go func() { served <- server.Serve(ctx) }()
	called := make(chan error, 1)
	go func() { called <- control.NewClient(path).Reconcile(t.Context()) }()
	<-started

	cancel()
	if err := <-called; err == nil {
		t.Error("the client got an answer from a server that stopped")
	}
	select {
	case err := <-served:
		t.Fatalf("Serve returned while a connection's work ran: %v", err)
	default:
	}
	close(release)
	if err := <-served; err != nil {
		t.Errorf("serve: %v", err)
	}
	if _, err := os.Lstat(path); !errors.Is(err, fs.ErrNotExist) {
		t.Errorf("the socket outlived its server: %v", err)
	}
	if err := server.Close(); err != nil {
		t.Errorf("closing a stopped server: %v", err)
	}
}

func TestCloseStopsServe(t *testing.T) {
	path := filepath.Join(privateFolder(t), "search.sock")
	server, err := control.Listen(path, control.Mux{}, control.Options{})
	if err != nil {
		t.Fatal(err)
	}
	served := make(chan error, 1)
	go func() { served <- server.Serve(t.Context()) }()
	if err := server.Close(); err != nil {
		t.Fatal(err)
	}
	if err := <-served; err != nil {
		t.Errorf("serve: %v", err)
	}
	if _, err := os.Lstat(path); !errors.Is(err, fs.ErrNotExist) {
		t.Errorf("the socket outlived its server: %v", err)
	}
	if err := server.Close(); err != nil {
		t.Errorf("closing again: %v", err)
	}
}

func TestAQuietConnectionIsCutOffAtTheTimeout(t *testing.T) {
	clock := testkit.NewManualClock(time.Date(2026, 12, 24, 10, 0, 0, 0, time.UTC))
	waits := make(chan time.Duration, 16)
	after := func(d time.Duration) <-chan time.Time {
		fire := clock.After(d)
		waits <- d
		return fire
	}
	s := newService()
	path := filepath.Join(privateFolder(t), "search.sock")
	server, err := control.Listen(path, s.mux(), control.Options{After: after, Timeout: 5 * time.Second})
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(t.Context())
	served := make(chan error, 1)
	go func() { served <- server.Serve(ctx) }()
	defer func() {
		cancel()
		<-served
	}()

	slow, err := net.Dial("unix", path)
	if err != nil {
		t.Fatal(err)
	}
	defer slow.Close()
	if wait := <-waits; wait != 5*time.Second {
		t.Fatalf("waits %v for a request, want the timeout", wait)
	}
	clock.Advance(4 * time.Second)
	if _, err := slow.Write([]byte(`{"v":1,"op":"reconcile"}` + "\n")); err != nil {
		t.Fatal(err)
	}
	if answer, err := bufio.NewReader(slow).ReadString('\n'); err != nil || answer != `{"v":1,"ok":true}`+"\n" {
		t.Errorf("a request just inside the timeout: %q, %v", answer, err)
	}

	quiet, err := net.Dial("unix", path)
	if err != nil {
		t.Fatal(err)
	}
	defer quiet.Close()
	// The server timed the slow connection's answer before it wrote it, and then the quiet one's request.
	<-waits
	<-waits
	clock.Advance(5 * time.Second)
	if read, err := quiet.Read(make([]byte, 64)); !errors.Is(err, io.EOF) {
		t.Errorf("a quiet connection read %d bytes, %v; want it dropped", read, err)
	}
	if got := s.calls.List(); !slices.Equal(got, []contracttest.Call{{Fake: "reconciler", Method: "Reconcile"}}) {
		t.Errorf("calls %v, want the one request", got)
	}
}

func TestTheClientGivesUpWhenItsContextEnds(t *testing.T) {
	s := newService()
	started, release := make(chan struct{}), make(chan struct{})
	defer close(release)
	s.reconciler.Answer = func(int) error {
		close(started)
		<-release
		return nil
	}
	path := filepath.Join(privateFolder(t), "search.sock")
	serve(t, path, s.mux())

	ctx, cancel := context.WithCancel(t.Context())
	called := make(chan error, 1)
	go func() { called <- control.NewClient(path).Reconcile(ctx) }()
	<-started
	cancel()
	if err := <-called; !errors.Is(err, context.Canceled) {
		t.Errorf("got %v, want the context's error", err)
	}
}
