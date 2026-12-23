package ws

import (
	"bufio"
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
// and close at once with it. Every wait it makes is timed on the Options' clock.
type Conn struct {
	netConn net.Conn
	reader  *bufio.Reader
	role    role
	opts    Options
	random  io.Reader // where a client's masking keys come from

	reading sync.Mutex    // held by the one goroutine reading frames
	writing chan struct{} // holds a token while a frame is written, so frames never interleave

	state     sync.Mutex
	closeSent bool          // a close frame is sent or on its way: no frame but that close may follow
	cause     error         // why the connection ended, once it has
	ended     chan struct{} // closed once the network connection is dropped
}

// newConn makes a connection over a network connection whose opening handshake is done, reading through reader,
// which may hold bytes the peer sent after its handshake. A client's connection masks its frames with keys from
// random.
func newConn(netConn net.Conn, reader *bufio.Reader, role role, opts Options, random io.Reader) *Conn {
	return &Conn{netConn: netConn, reader: reader, role: role, opts: opts, random: random,
		writing: make(chan struct{}, 1), ended: make(chan struct{})}
}

// Read returns the next data message, its frames joined. On the way it answers the peer's pings, and the peer's
// close, which ends the connection. A frame RFC 6455 doesn't allow fails the connection: Read sends a close with the
// code that says why (ProtocolError, InvalidData for text that isn't UTF-8), drops the connection and returns a
// CloseError with that code. Once the connection has ended, Read returns why: a CloseError with the peer's code and
// reason, or one with the code this end failed it with, or another error. One goroutine at a time may read.
func (c *Conn) Read() (Kind, []byte, error) {
	c.reading.Lock()
	defer c.reading.Unlock()
	return c.next()
}

// Write sends a data message as one frame. Text must be UTF-8. Once a close is on its way, Write refuses with
// ErrClosing.
func (c *Conn) Write(kind Kind, data []byte) error {
	if kind != Text && kind != Binary || kind == Text && !utf8.Valid(data) {
		return ErrBadMessage
	}
	return c.send(opcode(kind), data)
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
// error, unless the connection had ended already.
func (c *Conn) lost(err error) error {
	return c.drop(fmt.Errorf("%w: %w", ErrLost, err))
}

// drop ends the connection, closing its network connection, and returns why it ended: the cause given, or the
// cause of an end that came first.
func (c *Conn) drop(cause error) error {
	c.state.Lock()
	defer c.state.Unlock()
	if c.cause == nil {
		c.cause = cause
		_ = c.netConn.Close()
		close(c.ended)
	}
	return c.cause
}

// endedWith is why the connection ended, or nil while it lasts.
func (c *Conn) endedWith() error {
	c.state.Lock()
	defer c.state.Unlock()
	return c.cause
}
