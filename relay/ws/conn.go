package ws

import (
	"bufio"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"net"
	"sync"
	"time"
	"unicode/utf8"
)

// role is which end of a connection this is: it decides which way frames are masked.
type role bool

const (
	roleServer role = false
	roleClient role = true
)

// Kind is a data message's kind.
type Kind byte

// The kinds of data message.
const (
	// Text is a message of UTF-8 text.
	Text Kind = 1
	// Binary is a message of bytes.
	Binary Kind = 2
)

// Conn is one WebSocket connection, from Accept or Dial. One goroutine at a time reads; any number may write, ping
// and close at once with it. Ping and Close wait until a deadline their caller passes, and a close the connection
// starts itself waits at most the Options' CloseWait, all on the Options' clock. Read and Write wait on the network
// with no deadline of their own: a peer that stops reading is dropped only by a Ping or a Close.
//
// Bound: pongs holds one channel for each Ping going, which forgets its own as it returns, and a pong forgets
// the pings it answers, as TestALaterPongAnswersEarlierPings and TestPingDropsAPeerThatNeverAnswersAtTheDeadline
// show: a peer adds none.
type Conn struct {
	netConn net.Conn
	reader  *bufio.Reader
	role    role
	opts    Options
	random  io.Reader // where a client's masking keys come from

	reading sync.Mutex    // held by the one goroutine reading frames
	writing chan struct{} // holds a token while a frame is written, so frames never interleave

	state     sync.Mutex
	closeSent bool                     // a close frame is sent or on its way: no frame but that close may follow
	cause     error                    // why the connection ended, once it has
	ended     chan struct{}            // closed once the network connection is dropped
	pings     uint64                   // how many pings were sent, which numbers their payloads
	pongs     map[uint64]chan struct{} // the pings waiting for a pong, by number
}

// newConn makes a connection over a network connection whose opening handshake is done, reading through reader,
// which may hold bytes the peer sent after its handshake. A client's connection masks its frames with keys from
// random.
func newConn(netConn net.Conn, reader *bufio.Reader, role role, opts Options, random io.Reader) *Conn {
	return &Conn{netConn: netConn, reader: reader, role: role, opts: opts, random: random,
		writing: make(chan struct{}, 1), ended: make(chan struct{}), pongs: map[uint64]chan struct{}{}}
}

// Read returns the next data message, its frames joined. On the way it answers the peer's pings, and the peer's
// close, which ends the connection. A frame RFC 6455 doesn't allow fails the connection: Read sends a close with the
// code that says why (ProtocolError; InvalidData for text that isn't UTF-8; MessageTooBig for a message over the
// Options' MaxMessage, refused on its frame's header before any of its payload is read), drops the connection and
// returns a CloseError with that code. Once the connection has ended, Read returns why: a CloseError with the peer's
// code and reason, or one with the code this end failed it with, or another error. One goroutine at a time may read.
func (c *Conn) Read() (Kind, []byte, error) {
	c.reading.Lock()
	defer c.reading.Unlock()
	return c.next()
}

// Write sends a data message as one frame. Text must be UTF-8. It waits for the frames before it to be written, and
// for the network to take its own, with no deadline: a peer that stops reading holds it until a Ping or a Close
// drops the connection at its deadline, and Write returns why the connection ended. Once a close is on its way,
// Write refuses with ErrClosing.
func (c *Conn) Write(kind Kind, data []byte) error {
	if kind != Text && kind != Binary || kind == Text && !utf8.Valid(data) {
		return ErrBadMessage
	}
	return c.send(opcode(kind), data)
}

// Ping sends a ping and waits for its pong until the deadline, on the Options' clock. A pong comes to the goroutine
// that is reading, so Ping needs a Read running: with none, no pong is seen. A pong answers its own ping and every
// ping sent before it. When the deadline comes first, Ping drops the connection, which ends a running Read with the
// same error, and returns ErrNoPong. The zero time names no deadline: Ping refuses it with ErrNoDeadline and sends
// nothing.
func (c *Conn) Ping(deadline time.Time) error {
	stop, err := c.until(deadline)
	if err != nil {
		return err
	}
	number, payload, ponged := c.expectPong()
	defer c.forgetPong(number)
	if err := c.within(stop, ErrNoPong, func() error { return c.send(opPing, payload) }); err != nil {
		return err
	}
	select {
	case <-ponged:
		return nil
	case <-c.ended:
		return c.endedWith()
	case <-stop:
		return c.drop(ErrNoPong)
	}
}

// Close ends the connection with the closing handshake: it sends a close with the code and reason, waits until the
// deadline, on the Options' clock, for the peer's close, then drops the connection. Data that comes before the
// peer's close goes to a Read that is running; with none running, Close reads it and drops it. Close returns
// ErrNoCloseAnswer when the deadline came first; ErrBadClose, sending nothing, for a code no close frame may carry
// (any but 1000 to 1003, 1007 to 1014 and 3000 to 4999) or a reason over 123 bytes or not UTF-8; ErrNoDeadline,
// sending nothing, for the zero time, which names no deadline; and nil otherwise, as when the connection had ended
// already.
func (c *Conn) Close(code Code, reason string, deadline time.Time) error {
	if !code.sendable() || len(reason) > maxControlPayload-2 || !utf8.ValidString(reason) {
		return ErrBadClose
	}
	stop, err := c.until(deadline)
	if err != nil {
		return err
	}
	if c.markCloseSent() {
		payload := closePayload(code, reason)
		_ = c.within(stop, ErrNoCloseAnswer, func() error { return c.send(opClose, payload) })
	}
	if c.reading.TryLock() {
		go c.discard()
	}
	select {
	case <-c.ended:
	case <-stop:
		c.drop(ErrNoCloseAnswer)
	}
	if err := c.endedWith(); errors.Is(err, ErrNoCloseAnswer) {
		return err
	}
	return nil
}

// discard reads for Close, which took the read lock for it, and drops the data until the connection ends.
func (c *Conn) discard() {
	defer c.reading.Unlock()
	for {
		if _, _, err := c.next(); err != nil {
			return
		}
	}
}

// until is a channel that fires at the deadline, on the Options' clock, or ErrNoDeadline for the zero time, which
// names no deadline.
func (c *Conn) until(deadline time.Time) (<-chan time.Time, error) {
	if deadline.IsZero() {
		return nil, ErrNoDeadline
	}
	return c.opts.Clock.After(deadline.Sub(c.opts.Clock.Now())), nil
}

// expectPong numbers a new ping, and returns its number, its payload and a channel that closes when its pong comes.
func (c *Conn) expectPong() (uint64, []byte, <-chan struct{}) {
	c.state.Lock()
	defer c.state.Unlock()
	c.pings++
	ponged := make(chan struct{})
	c.pongs[c.pings] = ponged
	return c.pings, binary.BigEndian.AppendUint64(nil, c.pings), ponged
}

// forgetPong stops waiting for a ping's pong.
func (c *Conn) forgetPong(number uint64) {
	c.state.Lock()
	defer c.state.Unlock()
	delete(c.pongs, number)
}

// pong takes a pong: when its payload numbers a ping this end sent, it answers that ping and every ping before it.
// Any other pong, which RFC 6455 lets a peer send unasked, answers nothing.
func (c *Conn) pong(payload []byte) {
	if len(payload) != 8 {
		return
	}
	number := binary.BigEndian.Uint64(payload)
	c.state.Lock()
	defer c.state.Unlock()
	for waiting, ponged := range c.pongs {
		if waiting <= number {
			close(ponged)
			delete(c.pongs, waiting)
		}
	}
}

// within runs work, and drops the connection with the cause given if stop fires first, which ends the work. It
// returns the work's error, or why the connection ended.
func (c *Conn) within(stop <-chan time.Time, cause error, work func() error) error {
	done := make(chan error, 1)
	go func() { done <- work() }()
	select {
	case err := <-done:
		return err
	case <-stop:
		dropped := c.drop(cause)
		<-done
		return dropped
	}
}

// markCloseSent records that a close frame is on its way, and reports whether this call is the first to say so,
// which sends it.
func (c *Conn) markCloseSent() bool {
	c.state.Lock()
	defer c.state.Unlock()
	first := !c.closeSent && c.cause == nil
	c.closeSent = true
	return first
}

// lost drops a connection whose network connection failed, and returns why the connection ended: the network's
// error, its text without addresses, unless the connection had ended already.
func (c *Conn) lost(err error) error {
	return c.drop(fmt.Errorf("%w: %w", ErrLost, addressFree{err}))
}

// drop ends the connection, closing its network connection, and returns why it ended: the cause given, or the
// cause of an end that came first.
func (c *Conn) drop(cause error) error {
	c.state.Lock()
	first := c.cause == nil
	if first {
		c.cause = cause
	}
	ended := c.cause
	c.state.Unlock()
	// Closing may take a moment (TLS says goodbye), so it happens outside the lock; whoever waits on ended sees the
	// network connection closed.
	if first {
		_ = c.netConn.Close()
		close(c.ended)
	}
	return ended
}

// endedWith is why the connection ended, or nil while it lasts.
func (c *Conn) endedWith() error {
	c.state.Lock()
	defer c.state.Unlock()
	return c.cause
}
