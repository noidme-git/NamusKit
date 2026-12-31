// Package httpserver serves a relay service's HTTP routes within bounds, as every server of the relay's does: the time a
// client has to send a request's header and the whole request, the time it has to take the answer, the time an idle
// connection stays open, the bytes of a request's header, and the bytes of its body, which no route reads past,
// whatever it bounds of its own. net/http reads a bound of zero as none, so Serve refuses one, and serves nothing
// without every bound. It's the one place the relay makes an http.Server, as the layout tests check.
//
// A service's configuration gives the first five bounds as Limits, under "limits":
//
//	"limits": {"readHeader": "10s", "read": "30s", "write": "30s", "idle": "2m", "headerBytes": 16384}
//
// The service fills in its own defaults before it reads them, so a bound left out keeps its default, and Check
// refuses one given as zero. The body's bound is the service's own: the most any of its routes reads, or zero for a
// service whose requests carry no body.
//
// The server's own error log names clients' addresses ("http: panic serving 192.0.2.1:41000: …"), so it writes
// nothing: the service counts its lines. An OPTIONS * reaches the service's handler, as every other request does.
//
// Serve answers until its context ends; then it takes no more requests, lets those it's answering finish, for up to
// the service's wait, and cuts off the rest. net/http neither waits for nor ends a connection a handler takes over, as a
// WebSocket's handshake does: a service whose routes upgrade connections asks for each request's context to end with
// Serve's (Upgrades), so its handlers close what they took, and waits for them itself.
//
// Level: organism.
package httpserver

import (
	"context"
	"errors"
	"fmt"
	"log"
	"net"
	"net/http"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// Limits bound what one client may hold of a server, as a service's configuration gives them: each above zero.
type Limits struct {
	// ReadHeader is the time a client has to send a request's header.
	ReadHeader config.Duration `json:"readHeader"`
	// Read is the time a client has to send a whole request, its body with it.
	Read config.Duration `json:"read"`
	// Write is the time a client has to take an answer, from the end of its request's header.
	Write config.Duration `json:"write"`
	// Idle is the time a connection stays open between two requests.
	Idle config.Duration `json:"idle"`
	// HeaderBytes is the most bytes a request's header holds.
	HeaderBytes config.Size `json:"headerBytes"`
}

// Unbounded is a bound of zero, which bounds nothing: without it, a server would wait for a client, or hold what one
// sends, without end.
const Unbounded strict.Problem = "not above zero: a server without this bound waits or holds without end"

// Check refuses, into refusals at path, each bound of zero, at its key under path.
func (l Limits) Check(path string, refusals *strict.Collector) {
	for _, b := range l.bounds() {
		if b.value <= 0 {
			refusals.Refuse(path+"."+b.key, Unbounded)
		}
	}
}

// bound is one of the limits: its key in a configuration, and its value.
type bound struct {
	key   string
	value int64
}

// bounds lists the limits, each by its key.
func (l Limits) bounds() []bound {
	return []bound{{"readHeader", int64(l.ReadHeader)}, {"read", int64(l.Read)}, {"write", int64(l.Write)},
		{"idle", int64(l.Idle)}, {"headerBytes", int64(l.HeaderBytes)}}
}

// Options are how Serve serves: within which bounds, how long it waits for the requests running as it stops, what
// counts its error log's lines, and whether its routes upgrade connections.
type Options struct {
	// Limits bound what one client may hold of the server: each above zero.
	Limits Limits
	// BodyBytes is the most bytes of a request's body the server reads, whatever a route bounds of its own: the most
	// any of its routes reads, or zero for a server whose requests carry none.
	BodyBytes int64
	// ShutdownWait is how long the server lets the requests it's answering finish once it's told to stop, before it
	// cuts them off.
	ShutdownWait time.Duration
	// Errors counts each line of the server's own error log, which it writes nowhere, as the lines name clients'
	// addresses; nil drops them.
	Errors func()
	// Upgrades ends each request's context as Serve's ends, for a server whose routes take connections over, as a
	// WebSocket's handshake does, so its handlers close them. Without it, a request runs on to its end as the server
	// stops, within ShutdownWait.
	Upgrades bool
}

// Error is a refusal of Serve's.
type Error string

// Error renders the refusal.
func (e Error) Error() string { return string(e) }

// ErrUnbounded is options with a bound of zero, which net/http reads as none, or a body's bound below zero. Serve's
// error names the bound after it.
const ErrUnbounded Error = "httpserver: a bound of zero, which bounds nothing"

// check refuses options without every bound, naming the first one missing.
func (o Options) check() error {
	for _, b := range o.Limits.bounds() {
		if b.value <= 0 {
			return fmt.Errorf("%w: %s", ErrUnbounded, b.key)
		}
	}
	if o.BodyBytes < 0 {
		return fmt.Errorf("%w: bodyBytes", ErrUnbounded)
	}
	return nil
}

// Serve answers with handler on listener, within o's bounds, until ctx ends; then it takes no more requests, lets those
// it's answering finish, for up to o.ShutdownWait, cuts off the rest, and returns nil. It returns the server's error
// when it fails before, and ErrUnbounded for options without every bound, serving nothing. It closes listener,
// whatever it returns.
func Serve(ctx context.Context, listener net.Listener, handler http.Handler, o Options) error {
	if err := o.check(); err != nil {
		_ = listener.Close()
		return err
	}
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	server := &http.Server{
		Handler:                      http.MaxBytesHandler(handler, o.BodyBytes),
		ReadHeaderTimeout:            time.Duration(o.Limits.ReadHeader),
		ReadTimeout:                  time.Duration(o.Limits.Read),
		WriteTimeout:                 time.Duration(o.Limits.Write),
		IdleTimeout:                  time.Duration(o.Limits.Idle),
		MaxHeaderBytes:               int(o.Limits.HeaderBytes),
		DisableGeneralOptionsHandler: true,
		ErrorLog:                     log.New(countedLines(o.Errors), "", 0),
	}
	if o.Upgrades {
		server.BaseContext = func(net.Listener) context.Context { return ctx }
	}
	stopped := make(chan struct{})
	go func() {
		defer close(stopped)
		<-ctx.Done()
		waiting, waited := context.WithTimeout(context.Background(), o.ShutdownWait)
		defer waited()
		if server.Shutdown(waiting) != nil {
			_ = server.Close()
		}
	}()
	err := server.Serve(listener)
	cancel()
	<-stopped
	if errors.Is(err, http.ErrServerClosed) {
		return nil
	}
	return err
}

// countedLines is a log's writer that counts each line it's given, and writes none: a log.Logger writes each line with
// one Write.
type countedLines func()

// Write counts a line, and drops it.
func (count countedLines) Write(line []byte) (int, error) {
	if count != nil {
		count()
	}
	return len(line), nil
}
