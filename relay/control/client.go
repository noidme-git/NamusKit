package control

import (
	"context"
	"errors"
	"net"
	"os"
	"path/filepath"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// Client gives a control socket's ops to the service that listens on it, as the contract seams that do them
// (Evicter, BlobRemover, Reconciler and HealthReporter), so the code that gives orders takes those seams. Each call
// checks its values as the seam says, then that the socket and its folder are their owner's alone, and that their
// owner is the program's own user, and then makes a connection of its own; so a service that isn't running, or that
// has started again, costs one call an error, and the client nothing. Several goroutines may use a client at once.
//
// A call returns ctx's error when ctx ends first; an answer that refuses the request or says the service failed as a
// strict.Problem with the answer's words, which errors.Is finds among UnknownOp, Failed and the problems a service
// gives; NotAnAnswer for a line that isn't an answer to the request; OpenFolder, OpenSocket, NotASocket or
// ForeignOwner, sending nothing, for a socket it won't trust; and an error from the system when it can't reach the
// socket, as when the service isn't running.
type Client struct {
	path  string
	owner int // the user's ID the socket and its folder must belong to: the program's own
}

// NewClient makes a client of the control socket at path, which the program's own user must own.
func NewClient(path string) *Client {
	return &Client{path: path, owner: os.Geteuid()}
}

// Evict asks the service to evict e, as contract.Evicter says. It returns e's refusals, and sends nothing, for an
// eviction Validate refuses; and TooLong, sending nothing, for one too long for a line, which the caller splits.
func (c *Client) Evict(ctx context.Context, e contract.Eviction) error {
	if err := e.Validate(); err != nil {
		return err
	}
	_, err := c.call(ctx, request{Op: opEvict, Eviction: e})
	return err
}

// DeleteBlob asks the service to delete the blob whose SHA-256 is hash, as contract.BlobRemover says. It returns
// nostr.NotLowercaseHex, and sends nothing, for a hash that isn't 64 lowercase hex digits.
func (c *Client) DeleteBlob(ctx context.Context, hash string) error {
	if problem := hashRefusal(hash); problem != "" {
		return problem
	}
	_, err := c.call(ctx, request{Op: opDeleteBlob, Hash: hash})
	return err
}

// Quarantine asks the service to quarantine the blob whose SHA-256 is hash, as contract.BlobRemover says. It returns
// nostr.NotLowercaseHex, and sends nothing, for a hash that isn't 64 lowercase hex digits.
func (c *Client) Quarantine(ctx context.Context, hash string) error {
	if problem := hashRefusal(hash); problem != "" {
		return problem
	}
	_, err := c.call(ctx, request{Op: opQuarantine, Hash: hash})
	return err
}

// Reconcile asks the service to reconcile what it keeps with the relay's store, as contract.Reconciler says, and
// waits until it has, or ctx ends.
func (c *Client) Reconcile(ctx context.Context) error {
	_, err := c.call(ctx, request{Op: opReconcile})
	return err
}

// Health asks the service how it is doing, as contract.HealthReporter says.
func (c *Client) Health(ctx context.Context) (contract.Health, error) {
	answer, err := c.call(ctx, request{Op: opHealth})
	if err != nil {
		return contract.Health{}, err
	}
	return *answer.Health, nil
}

// call sends r on a connection of its own and returns the answer, once it's checked to be one to r.
func (c *Client) call(ctx context.Context, r request) (response, error) {
	r.V = Version
	line, err := encodeLine(r)
	if err != nil {
		return response{}, err
	}
	if err := checkFolder(filepath.Dir(c.path), c.owner); err != nil {
		return response{}, err
	}
	if err := checkSocket(c.path, c.owner); err != nil {
		return response{}, err
	}
	var dialer net.Dialer
	conn, err := dialer.DialContext(ctx, "unix", c.path)
	if err != nil {
		return response{}, err
	}
	defer conn.Close()
	stop := context.AfterFunc(ctx, func() { _ = conn.Close() })
	defer stop()
	answer, err := exchange(conn, line)
	if ctxErr := ctx.Err(); err != nil && ctxErr != nil {
		return response{}, ctxErr
	}
	if err != nil {
		return response{}, err
	}
	return answer, answer.check(r.Op)
}

// exchange writes line on conn and reads the answer's line; NotAnAnswer for one too long, or that isn't an answer's
// JSON.
func exchange(conn net.Conn, line []byte) (response, error) {
	if _, err := conn.Write(line); err != nil {
		return response{}, err
	}
	answerLine, err := readLine(conn)
	if errors.Is(err, TooLong) {
		return response{}, NotAnAnswer
	}
	if err != nil {
		return response{}, err
	}
	var answer response
	if err := strict.DecodeFile(answerLine, &answer); err != nil {
		return response{}, NotAnAnswer
	}
	return answer, nil
}
