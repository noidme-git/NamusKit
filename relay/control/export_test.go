package control

import (
	"context"
	"net"
)

// The package's internal seams, for its own tests alone.

// ListenAs makes the control socket at path as Listen does, but takes the user whose ID is owner, rather than the
// program's own, to be the one the socket and its folder must belong to: so a test, which can't make a file another
// user owns, finds its own folder another user's.
func ListenAs(path string, mux Mux, opts Options, owner int) (*Server, error) {
	return listen(path, mux, opts, owner)
}

// NewClientAs makes a client of the control socket at path as NewClient does, but takes the user whose ID is owner,
// rather than the program's own, to be the one the socket and its folder must belong to.
func NewClientAs(path string, owner int) *Client {
	return &Client{path: path, owner: owner}
}

// ListenSocketAs makes the socket at path as ListenSocket does, but takes the user whose ID is owner, rather than the
// program's own, to be the one its folder must belong to.
func ListenSocketAs(path string, owner int) (*net.UnixListener, error) {
	return listenSocket(path, owner)
}

// DialSocketAs connects to the socket at path as DialSocket does, but takes the user whose ID is owner, rather than
// the program's own, to be the one the socket and its folder must belong to.
func DialSocketAs(ctx context.Context, path string, owner int) (net.Conn, error) {
	return dialSocket(ctx, path, owner)
}
