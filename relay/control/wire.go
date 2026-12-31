package control

import (
	"bufio"
	"encoding/json"
	"errors"
	"io"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// Version is the version of the protocol: the "v" every request and answer gives.
const Version = 1

// MaxLineBytes is the longest a request or an answer may be, in bytes, before its newline: 1 MiB, room for an
// eviction of some fifteen thousand IDs.
const MaxLineBytes = 1 << 20

// The problems a socket, its server and its clients find, beside strict's and contract's. Each says what's wrong,
// never with what.
const (
	// UnknownOp is a request for an op the socket doesn't route: one the protocol doesn't have, or one whose seam
	// the server's Mux doesn't give.
	UnknownOp strict.Problem = "not an op this socket takes"
	// NotForThisOp is a value a request gives that its op doesn't take, such as a hash in an eviction.
	NotForThisOp strict.Problem = "a value this op doesn't take"
	// UnsupportedVersion is a request whose "v" isn't Version.
	UnsupportedVersion strict.Problem = `not a version this socket takes: "v" is 1`
	// TooLong is a request longer than MaxLineBytes: a server refuses it, and a client sends none.
	TooLong strict.Problem = "longer than a control line may be"
	// Failed is a service that couldn't do what a request asked, for a reason it keeps to itself: the caller tries
	// again later.
	Failed strict.Problem = "the service couldn't do it"
	// NotAnAnswer is a line a client read that isn't an answer a control socket gives to its request.
	NotAnAnswer strict.Problem = "not an answer a control socket gives"
	// OpenFolder is a socket's folder that others than its owner may use, or a link in a folder's place.
	OpenFolder strict.Problem = "a folder others than its owner may use"
	// OpenSocket is a socket that others than its owner may use.
	OpenSocket strict.Problem = "a socket others than its owner may use"
	// ForeignOwner is a socket, or a socket's folder, that another user than the program's own owns: one the modes
	// would keep to that user, root included, which the modes let past.
	ForeignOwner strict.Problem = "a socket or a folder another user owns"
	// NotASocket is a file at a socket's path that isn't a socket.
	NotASocket strict.Problem = "not a socket"
	// InUse is a socket another server answers on.
	InUse strict.Problem = "a socket another server answers on"
)

// The ops, as a request names them.
const (
	opEvict      = "evict"
	opDeleteBlob = "delete-blob"
	opQuarantine = "quarantine"
	opReconcile  = "reconcile"
	opHealth     = "health"
)

// request is a request as its line gives it: the eviction's lists for evict, and the hash for delete-blob and
// quarantine.
type request struct {
	V  int    `json:"v"`
	Op string `json:"op"`
	contract.Eviction
	Hash string `json:"hash,omitempty"`
}

// check returns the refusals of the values the request gives beside its op, at their JSON paths: NotForThisOp for
// each its op doesn't take, and else the refusals of those it does.
func (r request) check() error {
	takesEviction, takesHash := r.Op == opEvict, r.Op == opDeleteBlob || r.Op == opQuarantine
	var refusals strict.Collector
	if !takesEviction {
		lists := []struct {
			key    string
			values []string
		}{{"ids", r.IDs}, {"addresses", r.Addresses}, {"keys", r.Keys}, {"hashes", r.Hashes}}
		for _, list := range lists {
			if len(list.values) > 0 {
				refusals.Refuse("$."+list.key, NotForThisOp)
			}
		}
	}
	if !takesHash && r.Hash != "" {
		refusals.Refuse("$.hash", NotForThisOp)
	}
	if err := refusals.Err(); err != nil {
		return err
	}
	switch {
	case takesEviction:
		return r.Eviction.Validate()
	case takesHash:
		if problem := hashRefusal(r.Hash); problem != "" {
			return strict.Errors{{Path: "$.hash", Problem: problem}}
		}
	}
	return nil
}

// hashRefusal is the problem with a blob's hash, as a contract.Ref names a blob: an empty problem for a hash that is
// one, 64 lowercase hex digits.
func hashRefusal(hash string) strict.Problem {
	problem, _ := errors.AsType[strict.Problem](contract.Ref{Type: contract.RefBlob, Value: hash}.Validate())
	return problem
}

// response is an answer as its line gives it.
type response struct {
	V      int              `json:"v"`
	OK     bool             `json:"ok"`
	Error  string           `json:"error,omitempty"`
	Health *contract.Health `json:"health,omitempty"`
}

// check returns nil when the answer is one a socket gives to a request for op that it did; the answer's words, as a
// strict.Problem, when it refuses the request or says the service failed; and NotAnAnswer for anything else.
func (r response) check(op string) error {
	switch {
	case r.V != Version:
	case r.OK && r.Error == "" && r.Health == nil && op != opHealth:
		return nil
	case r.OK && r.Error == "" && r.Health != nil && op == opHealth && r.Health.Validate() == nil:
		return nil
	case !r.OK && r.Error != "" && r.Health == nil:
		return strict.Problem(r.Error)
	}
	return NotAnAnswer
}

// encodeLine writes v's JSON and a newline; TooLong when the JSON is longer than MaxLineBytes.
func encodeLine(v any) ([]byte, error) {
	data, err := json.Marshal(v)
	if err != nil {
		return nil, err
	}
	if len(data) > MaxLineBytes {
		return nil, TooLong
	}
	return append(data, '\n'), nil
}

// readLine reads one line from r, and returns it without its newline: TooLong for a line longer than MaxLineBytes,
// of which it reads one byte more; and io.ErrUnexpectedEOF for one that ends before its newline.
func readLine(r io.Reader) ([]byte, error) {
	line, err := bufio.NewReader(io.LimitReader(r, MaxLineBytes+1)).ReadBytes('\n')
	switch {
	case err == nil:
		return line[:len(line)-1], nil
	case errors.Is(err, io.EOF) && len(line) > MaxLineBytes:
		return nil, TooLong
	case errors.Is(err, io.EOF):
		return nil, io.ErrUnexpectedEOF
	}
	return nil, err
}
