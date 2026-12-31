package main

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"path/filepath"
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/control"
	"github.com/noidme-git/NamusKit/relay/seal"
	"github.com/noidme-git/NamusKit/relay/staff"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// controlConfig is where the worker serves its staff channel (package staff): a Unix socket, in a folder only the
// services' user may use, which the worker makes, so the channel needs no listening port. A member of staff reaches
// it through the bridge, "mod-worker -config <file> -control -staff <member>", which the operator's SSH runs as the
// forced command of that member's key: SSH carries the session, and its configuration says whose it is. A key that
// may forward reaches the socket itself and may name any member, so each member's authorized_keys line, in the
// account the worker runs under, is restrict,command="mod-worker -config <file> -control -staff <member>" <key>, as
// the command's doc gives it (restrict, or no-port-forwarding,no-agent-forwarding,no-X11-forwarding,no-pty). Each
// request a session gives is signed by the member's own key, which Members gives the public half of, so a key that
// reaches the socket past its command names a member but can't sign as one.
type controlConfig struct {
	// Socket is the socket's absolute path, such as "/run/mod-worker/staff.sock".
	Socket string `json:"socket"`
	// Members are the members of staff the channel serves: each by their identity, as their bridge's -staff names
	// them, mapped to the npub of the key that signs their requests, which their own machine holds and no other
	// member has: two members with one key could each sign as the other, and the records would name either.
	//
	// Bound: fixed, the configuration's, read as the worker starts.
	Members map[string]string `json:"members"`
}

// What the staff channel's configuration, and a session's first line, are refused with. None names the member.
const (
	socketNotAbsolute strict.Problem = "not an absolute path: the worker and its bridge each find the socket by it"
	notAMember        strict.Problem = "not a member of staff: an identity of ASCII letters, digits, and - _ . or :"
	noMembers         strict.Problem = "no members: name each member of staff, mapped to the npub of their key"
	notAnNPub         strict.Problem = "not an npub: a member's key is the npub of the key that signs their requests"
	sharedKey         strict.Problem = "one key for two members, who could each sign as the other: give each their own"
	notListed         strict.Problem = "not a member the staff channel lists: the configuration gives no key for them"
)

// check records the refusals of the staff channel's configuration, at path: each once, naming no member.
func (c controlConfig) check(path string, refusals *strict.Collector) {
	if !filepath.IsAbs(c.Socket) {
		refusals.Refuse(path+".socket", socketNotAbsolute)
	}
	if len(c.Members) == 0 {
		refusals.Refuse(path+".members", noMembers)
	}
	isEachMember, isEachNPub, isEachTheirOwn := true, true, true
	given := make(map[string]bool, len(c.Members)) // the members' keys, decoded: one key's npub may be in either case
	for identity, npub := range c.Members {
		isEachMember = isEachMember && isMember(identity)
		key, err := seal.DecodeNPub(npub)
		if err != nil {
			isEachNPub = false
			continue
		}
		isEachTheirOwn = isEachTheirOwn && !given[key]
		given[key] = true
	}
	if !isEachMember {
		refusals.Refuse(path+".members", notAMember)
	}
	if !isEachNPub {
		refusals.Refuse(path+".members", notAnNPub)
	}
	if !isEachTheirOwn {
		refusals.Refuse(path+".members", sharedKey)
	}
}

// keys are the keys of the members the channel serves, as 64 lowercase hex digits, each under the member as the
// stores name them: "staff:" and their identity. It reads a configuration that check has passed.
func (c controlConfig) keys() map[string]string {
	keys := make(map[string]string, len(c.Members))
	for identity, npub := range c.Members {
		key, _ := seal.DecodeNPub(npub)
		keys["staff:"+identity] = key
	}
	return keys
}

// errNoChannel is a configuration a bridge is run with that serves no staff channel.
const errNoChannel problem = "the configuration serves no staff channel: give it control's socket"

// sessionLine is the line a bridge opens a session with, before the session's requests: the protocol's version, and
// the member of staff the session is for, by the identity the operator's access system gives them.
type sessionLine struct {
	V     int    `json:"v"`
	Staff string `json:"staff"`
}

// The bounds on a session's first line.
const (
	// sessionWait is how long a connection may take to send its first line.
	sessionWait = 10 * time.Second
	// mostSessionLine is the longest its first line may be, newline and all: a member's identity is 122 bytes at
	// most.
	mostSessionLine = 1 << 10
)

// serveStaff serves the staff channel on the worker's socket until ctx ends: each connection is one session, a
// member's, which its first line opens (see session), served by the worker's desk. Once ctx ends, it closes the
// socket and each session, waits for the sessions to end and for the plans their orders started, which end with ctx
// too, and returns, so the stores close after them. It logs a line when the socket stops taking connections before
// ctx ends.
func (o *opened) serveStaff(ctx context.Context, log func(line string)) {
	var sessions, runs sync.WaitGroup
	desk := o.deskOn(ctx, &runs)
	var lock sync.Mutex
	open := map[net.Conn]bool{}
	stop := context.AfterFunc(ctx, func() {
		_ = o.closeStaff()
		lock.Lock()
		defer lock.Unlock()
		for conn := range open {
			_ = conn.Close()
		}
	})
	defer stop()
	for {
		conn, err := o.staff.Accept()
		if err != nil {
			if ctx.Err() == nil {
				log("mod-worker: the staff channel stopped taking sessions")
			}
			break
		}
		lock.Lock()
		if ctx.Err() != nil { // the worker stopped as it took the connection: the close above may have passed it
			lock.Unlock()
			_ = conn.Close()
			break
		}
		open[conn] = true
		lock.Unlock()
		sessions.Go(func() {
			defer func() {
				lock.Lock()
				delete(open, conn)
				lock.Unlock()
				_ = conn.Close()
			}()
			o.session(ctx, conn, desk)
		})
	}
	sessions.Wait()
	runs.Wait()
}

// session runs the session conn carries: its first line opens it for a member of staff, and the desk serves its
// requests, each signed by the member's key, for that member, until the bridge ends it or ctx ends. A connection
// whose first line doesn't come within sessionWait, or doesn't open a session for a member, by an identity the case
// journal's rule takes and the configuration lists with their key, it answers with its refusal, and serves nothing.
func (o *opened) session(ctx context.Context, conn net.Conn, desk *desk) {
	lines := bufio.NewReaderSize(conn, mostSessionLine)
	_ = conn.SetReadDeadline(time.Now().Add(sessionWait))
	by, err := openSession(lines)
	if err != nil {
		_ = staff.Refuse(conn, err)
		return
	}
	key, isListed := o.members[by]
	if !isListed {
		_ = staff.Refuse(conn, notListed)
		return
	}
	_ = conn.SetReadDeadline(time.Time{})
	o.worker.tally.Add("staff.sessions", 1)
	// Serve ends with the connection, or ctx, and logs nothing.
	_ = staff.Serve(ctx, lines, conn, staff.Member{By: by, Key: key}, o.worker.clock.Now, desk)
}

// openSession reads a session's first line from lines and gives the member of staff it opens the session for, as the
// stores name them: "staff:" and their identity.
func openSession(lines *bufio.Reader) (string, error) {
	line, err := lines.ReadSlice('\n')
	if errors.Is(err, bufio.ErrBufferFull) {
		return "", staff.TooLong
	}
	if err != nil {
		return "", err
	}
	var opening sessionLine
	if err := strict.Decode(bytes.TrimSuffix(line, []byte("\n")), &opening); err != nil {
		return "", err
	}
	if opening.V != staff.Version {
		return "", strict.Errors{{Path: "$.v", Problem: staff.UnsupportedVersion}}
	}
	by := casejournal.Actor("staff:" + opening.Staff)
	if !by.IsStaff() {
		return "", notAMember
	}
	return string(by), nil
}

// isMember reports whether identity names a member of staff, by the case journal's rule.
func isMember(identity string) bool {
	return casejournal.Actor("staff:" + identity).IsStaff()
}

// bridgeTo carries a session for member, an identity, between stdin and stdout and the staff channel the
// configuration at path serves.
func bridgeTo(ctx context.Context, path, member string, stdin io.Reader, stdout io.Writer) error {
	c, err := readConfig(path)
	if err != nil {
		return fmt.Errorf("%s: %w", path, err)
	}
	if c.Control == nil {
		return errNoChannel
	}
	return ignoreEnd(bridge(ctx, c.Control.Socket, member, stdin, stdout))
}

// bridge carries a session for member, an identity, between in and out and the staff channel at socket, once it has
// checked the socket and its folder are the services' user's alone: it opens the session for member, then passes
// what in gives to the channel, and what the channel answers to out, until the channel ends the session, as it does
// once in has ended and each answer is written, or ctx ends.
func bridge(ctx context.Context, socket, member string, in io.Reader, out io.Writer) error {
	conn, err := control.DialSocket(ctx, socket)
	if err != nil {
		return err
	}
	defer conn.Close()
	stop := context.AfterFunc(ctx, func() { _ = conn.Close() })
	defer stop()
	opening, err := json.Marshal(sessionLine{V: staff.Version, Staff: member})
	if err != nil {
		return err
	}
	if _, err := conn.Write(append(opening, '\n')); err != nil {
		return err
	}
	go func() {
		_, _ = io.Copy(conn, in)
		if half, isHalf := conn.(interface{ CloseWrite() error }); isHalf {
			_ = half.CloseWrite() // the session's input has ended: the channel answers what it has, then ends it
		}
	}()
	_, err = io.Copy(out, conn)
	if ctx.Err() != nil {
		return ctx.Err()
	}
	return err
}
