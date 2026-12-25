package main

import (
	"context"
	"errors"
	"log"
	"mime"
	"net"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/gate/budget"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// The bounds the relay keeps on a client.
const (
	// headerWait is how long a client may take to send its request's header.
	headerWait = 10 * time.Second
	// requestWait is how long a request may take, and its answer, before it's a WebSocket connection: the NIP-11
	// document's, or the handshake's. A connection's own waits time it from then on.
	requestWait = 10 * time.Second
	// idleWait is how long an HTTP connection stays open between two requests.
	idleWait = 2 * time.Minute
	// maxHeaderBytes is the most bytes a request's header holds.
	maxHeaderBytes = 16 << 10
	// maxBodyBytes is the most bytes of a request's body the relay reads: none, as no request it answers has one,
	// the NIP-11 document's, a preflight's or a WebSocket handshake's.
	maxBodyBytes = 0
	// pingEvery is how often the relay pings each WebSocket connection.
	pingEvery = 30 * time.Second
	// pongWait is how long a ping waits for its pong before the relay drops the connection.
	pongWait = 20 * time.Second
	// shutdownWait is how long the relay lets the HTTP requests it's answering finish once it's told to stop.
	shutdownWait = 10 * time.Second
)

// informationType is the media type of a relay's NIP-11 document.
const informationType = "application/nostr+json"

// server answers the requests that reach the relay at its route. A request that asks for the NIP-11 document
// (Accept: application/nostr+json) gets it, with the CORS headers NIP-11 asks for, as does a browser's preflight; any
// other is a WebSocket handshake, whose connection the relay answers from its store, a message at a time, within its
// read budget, until either end closes it, or the server stops. A request at any other path is answered 404.
type server struct {
	store   *store
	route   string
	clock   ws.Clock // the connections' waits
	log     func(line string)
	count   func(name string, n int) // counts what the relay serves, under the names counterNames gives
	budgets *budgets                 // the read budget the connections spend
	// clientHeader is the header the relay's front gives each client's address in (clientAddress); "" for a front
	// that gives none.
	clientHeader string
	open         sessions
}

// ServeHTTP answers one request.
func (s *server) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	switch {
	case r.URL.Path != s.route:
		http.NotFound(w, r)
	case r.Method == http.MethodOptions:
		allowAnyOrigin(w.Header())
		w.WriteHeader(http.StatusNoContent)
	case r.Method == http.MethodGet && r.Header.Get("Upgrade") == "" && asksForInformation(r.Header):
		allowAnyOrigin(w.Header())
		w.Header().Set("Content-Type", informationType)
		_, _ = w.Write(s.store.generation().profile.information)
	default:
		s.connect(w, r)
	}
}

// asksForInformation reports whether a request's Accept header lists the NIP-11 document's media type, with a weight
// above zero.
func asksForInformation(header http.Header) bool {
	for _, line := range header.Values("Accept") {
		for item := range strings.SplitSeq(line, ",") {
			mediaType, params, err := mime.ParseMediaType(item)
			if err != nil || mediaType != informationType {
				continue
			}
			if weight, err := strconv.ParseFloat(params["q"], 64); err != nil || weight > 0 {
				return true
			}
		}
	}
	return false
}

// allowAnyOrigin gives the CORS headers NIP-11 asks for: any web page may read the relay's document.
func allowAnyOrigin(header http.Header) {
	header.Set("Access-Control-Allow-Origin", "*")
	header.Set("Access-Control-Allow-Headers", "*")
	header.Set("Access-Control-Allow-Methods", "GET, OPTIONS")
}

// connect takes a WebSocket handshake over, its connection reading messages no longer than the profile it finds lets
// a client send, opens the connection in the read budget of that profile's limits, from the client's address, and
// answers it until it ends. ws.Accept refuses a handshake RFC 6455 doesn't allow, with an HTTP status; one that comes
// once the server is stopping is refused with 503. A connection the budget refuses is told why, in a NOTICE, and
// closed as a policy violation.
func (s *server) connect(w http.ResponseWriter, r *http.Request) {
	if !s.open.begin() {
		http.Error(w, http.StatusText(http.StatusServiceUnavailable), http.StatusServiceUnavailable)
		return
	}
	defer s.open.end()
	g := s.store.generation()
	conn, err := ws.Accept(w, r, ws.Options{MaxMessage: g.profile.maxMessage, Clock: s.clock})
	if err != nil {
		return // Accept answered the request with its refusal
	}
	spend, decision, err := s.budgets.open(g.profile.limits, clientAddress(r, s.clientHeader))
	switch {
	case err != nil:
		s.log("a connection is closed, as the profile's budget is refused: " + err.Error())
		_ = conn.Close(ws.InternalError, "", s.clock.Now().Add(ws.DefaultCloseWait))
		return
	case decision.Refusal != "":
		s.count(refusedCount(string(decision.Refusal)), 1)
		if notice, err := nostr.NoticeMessage(g.profile.reasons.budget(decision)); err == nil {
			_ = conn.Write(ws.Text, notice)
		}
		_ = conn.Close(ws.PolicyViolation, "", s.clock.Now().Add(ws.DefaultCloseWait))
		return
	}
	s.count(countConnections, 1)
	defer spend.End()
	s.session(r.Context(), conn, spend)
}

// session answers conn's messages, one at a time, in the order they come, within spend, its share of the read
// budget, while it pings conn to keep it (keepAlive), until conn ends: when the client closes it, or the relay drops
// it, or ctx ends, when the relay closes it as going away. It returns once conn has ended, and nothing of it runs.
func (s *server) session(ctx context.Context, conn *ws.Conn, spend *budget.Connection) {
	quiet := make(chan struct{})
	var keeping sync.WaitGroup
	keeping.Go(func() { s.keepAlive(conn, quiet) })
	closed := make(chan struct{})
	goingAway := context.AfterFunc(ctx, func() {
		defer close(closed)
		_ = conn.Close(ws.GoingAway, "", s.clock.Now().Add(ws.DefaultCloseWait))
	})
	defer func() {
		if !goingAway() {
			<-closed
		}
		close(quiet)
		keeping.Wait()
	}()
	for {
		kind, message, err := conn.Read()
		if err != nil {
			return // the connection has ended
		}
		s.reply(conn, kind, message, spend)
	}
}

// reply sends the relay's replies to message, read within spend, from the generation the store serves from now, and
// counts what the answer did. A binary message is one the relay can't read: NIP-01's messages are text. A reply that
// can't be sent ends the replies, and the next read says why the connection ended. A fault writing a reply, which is
// one in the relay itself, closes the connection once the replies before it are sent.
func (s *server) reply(conn *ws.Conn, kind ws.Kind, message []byte, spend *budget.Connection) {
	g := s.store.generation()
	var replies [][]byte
	var did string
	var err error
	if kind == ws.Text {
		replies, did, err = g.answer(message, spend)
	} else {
		replies, did, err = g.notice(unreadable)
	}
	if did != "" {
		s.count(did, 1)
	}
	for _, reply := range replies {
		if conn.Write(ws.Text, reply) != nil {
			return
		}
	}
	if err != nil {
		s.count(countReplyFaults, 1)
		s.log("a reply the relay couldn't write: the connection is closed")
		_ = conn.Close(ws.InternalError, "", s.clock.Now().Add(ws.DefaultCloseWait))
	}
}

// keepAlive pings conn every pingEvery until quiet closes, and drops it when a pong doesn't come within pongWait: a
// client that stops reading, or whose network went, holds nothing of the relay's for long.
func (s *server) keepAlive(conn *ws.Conn, quiet <-chan struct{}) {
	for {
		select {
		case <-quiet:
			return
		case <-s.clock.After(pingEvery):
		}
		if conn.Ping(s.clock.Now().Add(pongWait)) != nil {
			return
		}
	}
}

// sessions counts the WebSocket connections a server answers, so it can wait for them when it stops: http.Server's
// Shutdown waits for none of them, as each was taken over from it.
type sessions struct {
	lock     sync.Mutex
	stopping bool
	running  sync.WaitGroup
}

// begin counts a connection in, and reports true; or reports false once the server is stopping.
func (s *sessions) begin() bool {
	s.lock.Lock()
	defer s.lock.Unlock()
	if s.stopping {
		return false
	}
	s.running.Add(1)
	return true
}

// end counts a connection out.
func (s *sessions) end() {
	s.running.Done()
}

// wait takes no more connections, and waits for those running to end.
func (s *sessions) wait() {
	s.lock.Lock()
	s.stopping = true
	s.lock.Unlock()
	s.running.Wait()
}

// serve answers the relay's clients on listener, as s answers them, until ctx ends. Then it closes each connection as
// going away, lets the HTTP requests it's answering finish, for up to shutdownWait, waits for every connection to
// end, and returns nil; or it returns the listener's failure. It logs that it's serving, and that it stopped; the
// HTTP server's own error log, whose lines name clients' addresses, is counted, never written.
func serve(ctx context.Context, listener net.Listener, s *server) error {
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	httpServer := newHTTPServer(ctx, s)
	shutDown := make(chan struct{})
	go func() {
		defer close(shutDown)
		<-ctx.Done()
		stopping, stopped := context.WithTimeout(context.Background(), shutdownWait)
		defer stopped()
		if httpServer.Shutdown(stopping) != nil {
			_ = httpServer.Close()
		}
	}()
	s.log("serving")
	err := httpServer.Serve(listener)
	cancel()
	<-shutDown
	s.open.wait()
	if !errors.Is(err, http.ErrServerClosed) {
		return err
	}
	s.log("stopped")
	return nil
}

// newHTTPServer makes the HTTP server that answers as s does, each request's context ending when ctx does, within the
// relay's bounds on a request, its body among them. Its own error log, whose lines name clients' addresses, writes
// nothing: s counts its lines (countHTTPErrors).
func newHTTPServer(ctx context.Context, s *server) *http.Server {
	return &http.Server{
		Handler:                      http.MaxBytesHandler(s, maxBodyBytes),
		BaseContext:                  func(net.Listener) context.Context { return ctx },
		ReadHeaderTimeout:            headerWait,
		ReadTimeout:                  requestWait,
		WriteTimeout:                 requestWait,
		IdleTimeout:                  idleWait,
		MaxHeaderBytes:               maxHeaderBytes,
		DisableGeneralOptionsHandler: true,
		ErrorLog:                     log.New(lineCounter(func() { s.count(countHTTPErrors, 1) }), "", 0),
	}
}

// lineCounter is a writer that counts what's written to it, and keeps none of it: a log.Logger writes each line with
// one Write.
type lineCounter func()

// Write counts one line, and drops it.
func (count lineCounter) Write(line []byte) (int, error) {
	count()
	return len(line), nil
}
