package ws

import (
	"bufio"
	"net"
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

// Conn is one WebSocket connection, from Accept or Dial.
type Conn struct {
	netConn net.Conn
	reader  *bufio.Reader
	role    role
	opts    Options
}

// newConn makes a connection over a network connection whose opening handshake is done, reading through reader,
// which may hold bytes the peer sent after its handshake.
func newConn(netConn net.Conn, reader *bufio.Reader, role role, opts Options) *Conn {
	return &Conn{netConn: netConn, reader: reader, role: role, opts: opts}
}
