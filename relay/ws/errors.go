package ws

import "strconv"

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
