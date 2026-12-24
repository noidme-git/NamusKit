package ws

import (
	"errors"
	"net"
	"strconv"
)

// Error is a reason a handshake or a connection fails, as a constant: errors.Is finds it through any wrapping.
type Error string

// Error renders the reason.
func (e Error) Error() string {
	return string(e)
}

// What Accept, Dial and a connection fail with.
const (
	// ErrNoMessageLimit is Options without a MaxMessage.
	ErrNoMessageLimit Error = "ws: options without a message limit"
	// ErrBadHandshake is an opening handshake RFC 6455 doesn't allow, from either side. The error that wraps it
	// says which part.
	ErrBadHandshake Error = "ws: not a WebSocket handshake"
	// ErrBadMessage is a message Write can't send: text that isn't UTF-8, or a kind other than Text and Binary.
	ErrBadMessage Error = "ws: a message no frame may carry"
	// ErrClosing is a frame to send once a close is on its way, after which RFC 6455 lets nothing but the close go.
	ErrClosing Error = "ws: the connection is closing"
	// ErrLost is a network connection that failed, or that the peer closed without a close frame. The error that
	// wraps it carries the network's own error, whose text names no network address.
	ErrLost Error = "ws: the connection was lost"
	// ErrNoPong is a ping whose pong didn't come by the deadline.
	ErrNoPong Error = "ws: no pong by the deadline"
	// ErrNoDeadline is a Ping or a Close given the zero time as its deadline, which names no time to wait until: it
	// sends nothing.
	ErrNoDeadline Error = "ws: no deadline given"
	// ErrNoCloseAnswer is a close the peer didn't answer with its own by the deadline.
	ErrNoCloseAnswer Error = "ws: the close wasn't answered by the deadline"
	// ErrBadClose is a close Close can't send: a code no close frame may carry, or a reason over 123 bytes or not
	// UTF-8.
	ErrBadClose Error = "ws: a close no frame may carry"
	// ErrBadURL is a URL Dial doesn't take: a scheme other than ws or wss, user info, a fragment, or no host. The
	// error that wraps it says which, never repeating the URL.
	ErrBadURL Error = "ws: not a URL Dial takes"
	// ErrCleartext is a ws:// URL to anything but a loopback address: cleartext goes no further than the machine.
	ErrCleartext Error = "ws: ws:// goes only to a loopback address; wss:// goes anywhere"
)

// Code is a close frame's status code, as RFC 6455 section 7.4 gives them.
type Code uint16

// The codes a connection closes with.
const (
	// NormalClosure is a close whose purpose is done.
	NormalClosure Code = 1000
	// GoingAway is an endpoint going away: a server shutting down, a client leaving.
	GoingAway Code = 1001
	// ProtocolError is a frame RFC 6455 doesn't allow.
	ProtocolError Code = 1002
	// UnsupportedData is a message of a kind the endpoint doesn't take.
	UnsupportedData Code = 1003
	// NoStatus stands for a close frame without a code. No frame carries it.
	NoStatus Code = 1005
	// InvalidData is a text message, or a close reason, that isn't UTF-8.
	InvalidData Code = 1007
	// PolicyViolation is a message against the endpoint's policy.
	PolicyViolation Code = 1008
	// MessageTooBig is a message longer than the endpoint reads.
	MessageTooBig Code = 1009
	// InternalError is a condition the endpoint didn't expect.
	InternalError Code = 1011
)

// CloseError is how a connection ended with a close frame: the code and reason the peer sent, or the code this end
// failed the connection with when it refused a frame. NoStatus stands for a close frame that had no code.
type CloseError struct {
	Code   Code
	Reason string
}

// Error renders the code alone: a reason is the peer's own text, so it stays out of anything that logs the error.
func (e CloseError) Error() string {
	return "ws: closed with " + strconv.Itoa(int(e.Code))
}

// addressFree is a network error whose text leaves out the addresses a net.OpError names, giving only what went wrong,
// so a server that logs it never writes a client's IP address or port. errors.Is and errors.As find the network's
// error through it.
type addressFree struct {
	err error
}

// Error renders what went wrong: a net.OpError's own error, without the operation and the addresses around it.
func (e addressFree) Error() string {
	var op *net.OpError
	if errors.As(e.err, &op) && op.Err != nil {
		return op.Err.Error()
	}
	return e.err.Error()
}

// Unwrap gives the network's error.
func (e addressFree) Unwrap() error {
	return e.err
}
