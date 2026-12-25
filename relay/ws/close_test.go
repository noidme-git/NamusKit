package ws_test

import (
	"bytes"
	"encoding/binary"
	"errors"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// watchedClock is a ManualClock that tells the test of each wait a connection starts on it, so the test moves the
// clock on only once the connection is waiting.
type watchedClock struct {
	*testkit.ManualClock
	waits chan time.Duration
}

func newWatchedClock() watchedClock {
	return watchedClock{testkit.NewManualClock(start()), make(chan time.Duration, 8)}
}

// After starts the wait, then tells the test of it, so the test's Advance never comes before the wait it moves on.
func (c watchedClock) After(d time.Duration) <-chan time.Time {
	fire := c.ManualClock.After(d)
	c.waits <- d
	return fire
}

// expectWait takes the next wait a connection started, and checks how long it is.
func (c watchedClock) expectWait(t *testing.T, want time.Duration) {
	t.Helper()
	if got := <-c.waits; got != want {
		t.Fatalf("waits %v, want %v", got, want)
	}
}

// watched is a server connection over a pipe whose waits run on a watched clock, with a close wait of 2 seconds.
func watched(t *testing.T) (*ws.Conn, *peer, watchedClock) {
	t.Helper()
	clock := newWatchedClock()
	opts := options()
	opts.Clock = clock
	opts.CloseWait = 2 * time.Second
	conn, client := accepted(t, opts)
	return conn, client, clock
}

// errorAsync runs work on its own goroutine, and gives its error.
func errorAsync(work func() error) <-chan error {
	done := make(chan error, 1)
	go func() { done <- work() }()
	return done
}

// expectCloseError checks that err is a close with the code and reason given.
func expectCloseError(t *testing.T, err error, want ws.CloseError) {
	t.Helper()
	var got ws.CloseError
	if !errors.As(err, &got) || got != want {
		t.Fatalf("ended with %v, want %+v", err, want)
	}
}

// inFive is the deadline the tests pass: five seconds after the clocks start.
func inFive() time.Time {
	return start().Add(5 * time.Second)
}

func TestCloseEndsWhenThePeerAnswers(t *testing.T) {
	conn, client, clock := watched(t)
	closed := errorAsync(func() error { return conn.Close(ws.GoingAway, "shutting down", inFive()) })
	clock.expectWait(t, 5*time.Second)
	sent := client.expectClose(1001)
	if reason := string(sent.payload[2:]); reason != "shutting down" {
		t.Errorf("reason %q, want %q", reason, "shutting down")
	}
	client.send(true, opClose, closePayload(1001, ""))
	client.expectEnd()
	if err := <-closed; err != nil {
		t.Fatalf("Close: %v", err)
	}
	_, _, err := conn.Read()
	expectCloseError(t, err, ws.CloseError{Code: ws.GoingAway})
}

func TestCloseDropsAPeerThatNeverAnswersAtTheDeadline(t *testing.T) {
	conn, client, clock := watched(t)
	closed := errorAsync(func() error { return conn.Close(ws.NormalClosure, "", inFive()) })
	clock.expectWait(t, 5*time.Second)
	client.expectClose(1000)
	clock.Advance(5 * time.Second)
	client.expectEnd()
	if err := <-closed; !errors.Is(err, ws.ErrNoCloseAnswer) {
		t.Fatalf("Close: %v, want ErrNoCloseAnswer", err)
	}
	if _, _, err := conn.Read(); !errors.Is(err, ws.ErrNoCloseAnswer) {
		t.Errorf("Read: %v, want ErrNoCloseAnswer", err)
	}
}

func TestCloseDropsAPeerThatNeverReadsAtTheDeadline(t *testing.T) {
	conn, client, clock := watched(t)
	closed := errorAsync(func() error { return conn.Close(ws.NormalClosure, "", inFive()) })
	clock.expectWait(t, 5*time.Second)
	clock.Advance(5 * time.Second)
	if err := <-closed; !errors.Is(err, ws.ErrNoCloseAnswer) {
		t.Fatalf("Close: %v, want ErrNoCloseAnswer", err)
	}
	client.expectEnd()
}

func TestCloseLeavesTheDataBeforeThePeersCloseToARunningRead(t *testing.T) {
	conn, client, clock := watched(t)
	read := readAsync(conn)
	// The pong shows the Read is running, so Close leaves the reading to it.
	client.run([]step{sendFrame(true, opPing, []byte("1")), expectFrame(opPong, []byte("1"))})
	closed := errorAsync(func() error { return conn.Close(ws.NormalClosure, "", inFive()) })
	clock.expectWait(t, 5*time.Second)
	client.expectClose(1000)
	if err := conn.Write(ws.Text, []byte("after the close")); !errors.Is(err, ws.ErrClosing) {
		t.Errorf("Write after the close: %v, want ErrClosing", err)
	}
	client.send(true, opText, []byte("late"))
	if got := <-read; got.err != nil || string(got.data) != "late" {
		t.Fatalf("read %q, %v; want the late message", got.data, got.err)
	}
	read = readAsync(conn)
	client.send(true, opClose, closePayload(1000, ""))
	client.expectEnd()
	expectCloseError(t, (<-read).err, ws.CloseError{Code: ws.NormalClosure})
	if err := <-closed; err != nil {
		t.Fatalf("Close: %v", err)
	}
}

func TestCloseRefusesWhatNoCloseFrameMayCarry(t *testing.T) {
	tests := []struct {
		name   string
		code   ws.Code
		reason string
	}{
		{"1005, for no code", ws.NoStatus, ""},
		{"1006", 1006, ""},
		{"0", 0, ""},
		{"2000", 2000, ""},
		{"5000", 5000, ""},
		{"a reason of 124 bytes", ws.NormalClosure, strings.Repeat("a", 124)},
		{"a reason that isn't UTF-8", ws.NormalClosure, "\xff"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			conn, client := accepted(t, options())
			// Nothing reads the pipe yet, so a close written would block here.
			if err := conn.Close(test.code, test.reason, inFive()); !errors.Is(err, ws.ErrBadClose) {
				t.Fatalf("Close: %v, want ErrBadClose", err)
			}
			written := errorAsync(func() error { return conn.Write(ws.Text, []byte("still open")) })
			client.run([]step{expectFrame(opText, []byte("still open"))})
			if err := <-written; err != nil {
				t.Fatal(err)
			}
		})
	}
}

func TestPingAndCloseRefuseTheZeroTime(t *testing.T) {
	// The zero time.Time names no deadline: Ping and Close refuse it and send nothing, and the connection lasts.
	tests := []struct {
		name string
		call func(conn *ws.Conn) error
	}{
		{"Ping", func(conn *ws.Conn) error { return conn.Ping(time.Time{}) }},
		{"Close", func(conn *ws.Conn) error { return conn.Close(ws.NormalClosure, "", time.Time{}) }},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			conn, client := accepted(t, options())
			if err := test.call(conn); !errors.Is(err, ws.ErrNoDeadline) {
				t.Fatalf("%s: %v, want ErrNoDeadline", test.name, err)
			}
			written := errorAsync(func() error { return conn.Write(ws.Text, []byte("still open")) })
			client.run([]step{expectFrame(opText, []byte("still open"))})
			if err := <-written; err != nil {
				t.Fatal(err)
			}
		})
	}
}

func TestTheConnectionAnswersThePeersClose(t *testing.T) {
	tests := []struct {
		name string
		sent []byte
		want ws.CloseError
		echo []byte
	}{
		{"a code and a reason", closePayload(1001, "going away"), ws.CloseError{Code: ws.GoingAway, Reason: "going away"},
			closePayload(1001, "")},
		{"no code", nil, ws.CloseError{Code: ws.NoStatus}, []byte{}},
		{"a code from the registry", closePayload(1012, ""), ws.CloseError{Code: 1012}, closePayload(1012, "")},
		{"an application's code", closePayload(4000, "done"), ws.CloseError{Code: 4000, Reason: "done"},
			closePayload(4000, "")},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			conn, client := accepted(t, options())
			read := readAsync(conn)
			client.send(true, opClose, test.sent)
			client.run([]step{expectFrame(opClose, test.echo)})
			client.expectEnd()
			expectCloseError(t, (<-read).err, test.want)
		})
	}
}

func TestACloseThePeerNeverReadsIsDroppedAfterTheCloseWait(t *testing.T) {
	tests := []struct {
		name string
		send []byte
		want ws.CloseError
	}{
		{"answering the peer's close", maskedClose(closePayload(1000, "")), ws.CloseError{Code: ws.NormalClosure}},
		{"failing on a frame", append(header(true, 0, opText, true, 1), masked([]byte{0xff})...),
			ws.CloseError{Code: ws.InvalidData}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			conn, client, clock := watched(t)
			read := readAsync(conn)
			client.raw(test.send)
			clock.expectWait(t, 2*time.Second)
			clock.Advance(2 * time.Second)
			expectCloseError(t, (<-read).err, test.want)
			client.expectEnd()
		})
	}
}

// maskedClose is a whole masked close frame with the payload given.
func maskedClose(payload []byte) []byte {
	return append(header(true, 0, opClose, true, uint64(len(payload))), masked(payload)...)
}

func TestPingWaitsForItsPong(t *testing.T) {
	conn, client := accepted(t, options())
	_ = readAsync(conn)
	pinged := errorAsync(func() error { return conn.Ping(inFive()) })
	ping := client.read()
	if ping.opcode != opPing || ping.masked {
		t.Fatalf("read %+v, want an unmasked ping", ping)
	}
	client.send(true, opPong, ping.payload)
	if err := <-pinged; err != nil {
		t.Fatalf("Ping: %v", err)
	}
}

func TestALaterPongAnswersEarlierPings(t *testing.T) {
	conn, client := accepted(t, options())
	_ = readAsync(conn)
	first := errorAsync(func() error { return conn.Ping(inFive()) })
	client.read()
	second := errorAsync(func() error { return conn.Ping(inFive()) })
	latest := client.read()
	client.send(true, opPong, latest.payload)
	for name, pinged := range map[string]<-chan error{"first": first, "second": second} {
		if err := <-pinged; err != nil {
			t.Errorf("%s Ping: %v", name, err)
		}
	}
}

func TestPingDropsAPeerThatNeverAnswersAtTheDeadline(t *testing.T) {
	conn, client, clock := watched(t)
	read := readAsync(conn)
	pinged := errorAsync(func() error { return conn.Ping(inFive()) })
	clock.expectWait(t, 5*time.Second)
	ping := client.read()
	// A pong that answers no ping doesn't count.
	client.send(true, opPong, binary.BigEndian.AppendUint64(bytes.Clone(ping.payload), 1))
	clock.Advance(5 * time.Second)
	client.expectEnd()
	if err := <-pinged; !errors.Is(err, ws.ErrNoPong) {
		t.Fatalf("Ping: %v, want ErrNoPong", err)
	}
	if err := (<-read).err; !errors.Is(err, ws.ErrNoPong) {
		t.Errorf("Read: %v, want ErrNoPong", err)
	}
}
