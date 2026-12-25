// Package monitortest is test support for the code that checks an instance's modules from outside: fakes of the
// modules a monitor's canaries reach, served in the test's process. Relay answers NIP-01's EVENT, REQ and CLOSE and
// NIP-42's AUTH as a relay does, and serves its information document (NIP-11) at the same URL; PushRelay opens a push
// relay's sealed requests and seals its answers, with a key and labels made from test words; ServeTLS serves any of
// them over TLS on loopback, and gives the Reach that connects a client to it whatever host the client's URL names.
// ToldStore keeps what a monitor told in memory. Their keys protect nothing. Only tests and other test support import
// this package, which the layout tests check.
//
// Level: organism.
// Test support.
package monitortest

import (
	"cmp"
	"context"
	"crypto/tls"
	"crypto/x509"
	"encoding/base64"
	"encoding/json"
	"errors"
	"io"
	"maps"
	"net"
	"net/http"
	"net/http/httptest"
	"slices"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/monitor"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/pushenv"
	"github.com/noidme-git/NamusKit/relay/pushenv/pushenvtest"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// MaxMessage is the longest message a Relay reads from a client.
const MaxMessage = 1 << 16

// certificateName is the name the certificate of httptest's TLS servers gives, which a Reach checks it against.
const certificateName = "example.com"

// Relay is a relay in the test's process that answers NIP-01's EVENT, REQ and CLOSE and NIP-42's AUTH, as a relay
// does, and serves its information document (NIP-11) at the same URL. It verifies each event, keeps those it takes,
// and gives a REQ the kept events its filter matches, as Given says, then EOSE. Make one with NewRelay; the test sets
// its exported fields before it serves.
type Relay struct {
	// URL is the relay's URL, which a login must name: Serve sets it, and a test that serves Handler itself sets it.
	URL string
	// DocumentURL is the URL its information document is at: Serve sets it.
	DocumentURL string
	// Challenge, when not empty, is sent in an AUTH on each connection, and then the relay takes events and requests
	// only once the connection has logged in over it.
	Challenge string
	// Refusals are the reasons the relay refuses each kind with.
	Refusals map[nostr.Kind]string
	// Forgets takes events without keeping them, as a store that lost them.
	Forgets bool
	// Document is the information document it serves.
	Document string
	// DocumentStatus is the status it serves its document with; zero means 200.
	DocumentStatus int
	// RefusesLogins refuses every login, as a gate refuses a banned key.
	RefusesLogins bool
	// Filters receives each REQ's filter, as the relay takes it, while it has room.
	Filters chan nostr.Filter
	// Kept receives each event the relay takes from a client and keeps, while it has room.
	Kept chan nostr.Event
	// Indexes, when not nil, is the relay whose events this one gives a REQ too, as a search relay gives what it
	// indexed of the relay it follows.
	Indexes *Relay
	// Cap, when above zero, is the most events the relay gives one REQ, as a relay's cap on one read.
	Cap int
	// Crowd, when not nil, gives the events that arrive right after each event the relay takes from a client, which
	// it keeps after it: such as other keys' events dated in the same second, which crowd a read of that second.
	Crowd func(taken nostr.Event) []nostr.Event

	lock   sync.Mutex
	kept   []nostr.Event
	logins []nostr.Event
}

// NewRelay makes a relay that takes every kind, asks for no login and serves a document with the name "Test relay".
func NewRelay() *Relay {
	return &Relay{Refusals: map[nostr.Kind]string{}, Document: `{"name":"Test relay","supported_nips":[1,11,42]}`,
		Filters: make(chan nostr.Filter, 64), Kept: make(chan nostr.Event, 64)}
}

// Serve serves the relay on loopback, over cleartext, until the test ends, and sets its URLs.
func (r *Relay) Serve(t testing.TB) *Relay {
	t.Helper()
	server := httptest.NewServer(r.Handler(t))
	t.Cleanup(server.Close)
	r.DocumentURL = server.URL
	r.URL = "ws" + strings.TrimPrefix(server.URL, "http")
	return r
}

// Handler answers the relay's requests, at whatever URL it's served: a GET for its document, and its socket.
func (r *Relay) Handler(t testing.TB) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, req *http.Request) {
		if req.Header.Get("Upgrade") == "" {
			r.serveDocument(w, req)
			return
		}
		// The connections wait on a clock that never moves, so no deadline of theirs passes during a test.
		conn, err := ws.Accept(w, req, ws.Options{MaxMessage: MaxMessage, Clock: testkit.NewManualClock(time.Time{})})
		if err != nil {
			t.Errorf("the relay took no connection: %v", err)
			return
		}
		r.answer(conn)
	})
}

// serveDocument serves the information document to a GET that asks for it.
func (r *Relay) serveDocument(w http.ResponseWriter, req *http.Request) {
	if req.Method != http.MethodGet || req.Header.Get("Accept") != "application/nostr+json" {
		http.Error(w, "not a request for the document", http.StatusBadRequest)
		return
	}
	w.Header().Set("Content-Type", "application/nostr+json")
	if r.DocumentStatus != 0 {
		w.WriteHeader(r.DocumentStatus)
	}
	_, _ = w.Write([]byte(r.Document))
}

// answer answers one connection's messages until it ends.
func (r *Relay) answer(conn *ws.Conn) {
	loggedIn := r.Challenge == ""
	if !loggedIn {
		send(conn, `["AUTH",`+Quoted(r.Challenge)+`]`)
	}
	for {
		_, data, err := conn.Read()
		if err != nil {
			return
		}
		var values []json.RawMessage
		var label string
		if json.Unmarshal(data, &values) != nil || len(values) < 2 || json.Unmarshal(values[0], &label) != nil {
			return
		}
		switch label {
		case "AUTH":
			loggedIn = r.login(conn, values[1]) || loggedIn
		case "EVENT":
			r.take(conn, values[1], loggedIn)
		case "REQ":
			r.request(conn, values, loggedIn)
		}
	}
}

// login answers a login, and reports whether it was one over the connection's challenge to this relay.
func (r *Relay) login(conn *ws.Conn, raw json.RawMessage) bool {
	event, err := nostr.ParseEvent(raw)
	if err != nil {
		return false
	}
	ok := event.Verify() == nil && event.Kind == nostr.LoginKind &&
		slices.Equal(event.TagValues("relay"), []string{r.URL}) &&
		slices.Equal(event.TagValues("challenge"), []string{r.Challenge})
	switch {
	case !ok:
		send(conn, okMessage(event.ID, false, "auth-required: not a login over this connection's challenge"))
		return false
	case r.RefusesLogins:
		send(conn, okMessage(event.ID, false, "restricted: this key may not log in"))
		return false
	}
	r.lock.Lock()
	r.logins = append(r.logins, event)
	r.lock.Unlock()
	send(conn, okMessage(event.ID, true, ""))
	return true
}

// take answers an EVENT: it refuses one it can't verify, one from a connection that hasn't logged in when it asks
// for logins, and one of a kind it refuses; and keeps the rest, unless it forgets them.
func (r *Relay) take(conn *ws.Conn, raw json.RawMessage, loggedIn bool) {
	event, err := nostr.ParseEvent(raw)
	switch {
	case err != nil:
		return
	case event.Verify() != nil:
		send(conn, okMessage(event.ID, false, "invalid: the signature doesn't verify"))
	case !loggedIn:
		send(conn, okMessage(event.ID, false, "auth-required: log in to publish"))
	case r.Refusals[event.Kind] != "":
		send(conn, okMessage(event.ID, false, r.Refusals[event.Kind]))
	default:
		if !r.Forgets {
			r.Keep(event)
			select {
			case r.Kept <- event:
			default:
			}
			if r.Crowd != nil {
				r.Keep(r.Crowd(event)...)
			}
		}
		send(conn, okMessage(event.ID, true, ""))
	}
}

// request answers a REQ with the events Given gives its first filter, then EOSE; or with CLOSED when the connection
// hasn't logged in and the relay asks for logins.
func (r *Relay) request(conn *ws.Conn, values []json.RawMessage, loggedIn bool) {
	var subscription string
	if len(values) < 3 || json.Unmarshal(values[1], &subscription) != nil {
		return
	}
	if !loggedIn {
		send(conn, `["CLOSED",`+Quoted(subscription)+`,"auth-required: log in to read"]`)
		return
	}
	filter, err := nostr.ParseFilter(values[2])
	if err != nil {
		send(conn, `["CLOSED",`+Quoted(subscription)+`,"invalid: a filter that doesn't read"]`)
		return
	}
	select {
	case r.Filters <- filter:
	default:
	}
	for _, event := range r.Given(filter) {
		written, _ := event.MarshalJSON()
		send(conn, `["EVENT",`+Quoted(subscription)+`,`+string(written)+`]`)
	}
	send(conn, `["EOSE",`+Quoted(subscription)+`]`)
}

// Given are the events a REQ with filter is given: those the relay keeps, and those of the relay it indexes, that
// filter matches, newest first, as a relay gives them, and within one second the last to arrive first; no more than
// Cap of them when Cap is above zero.
func (r *Relay) Given(filter nostr.Filter) []nostr.Event {
	kept := r.Events()
	if r.Indexes != nil {
		kept = append(kept, r.Indexes.Events()...)
	}
	var given []nostr.Event
	for _, event := range slices.Backward(kept) {
		if filter.Matches(event) {
			given = append(given, event)
		}
	}
	slices.SortStableFunc(given, func(a, b nostr.Event) int { return cmp.Compare(b.CreatedAt, a.CreatedAt) })
	if r.Cap > 0 && len(given) > r.Cap {
		given = given[:r.Cap]
	}
	return given
}

// Keep has the relay keep events, as if they had arrived, as a search relay indexes what it follows.
func (r *Relay) Keep(events ...nostr.Event) {
	r.lock.Lock()
	defer r.lock.Unlock()
	r.kept = append(r.kept, events...)
}

// Events are the events the relay keeps, in the order they arrived.
func (r *Relay) Events() []nostr.Event {
	r.lock.Lock()
	defer r.lock.Unlock()
	return slices.Clone(r.kept)
}

// LoggedIn are the logins the relay took.
func (r *Relay) LoggedIn() []nostr.Event {
	r.lock.Lock()
	defer r.lock.Unlock()
	return slices.Clone(r.logins)
}

// send writes message to conn, as a relay sends one.
func send(conn *ws.Conn, message string) {
	_ = conn.Write(ws.Text, []byte(message))
}

// Quoted is text as a JSON string.
func Quoted(text string) string {
	written, _ := json.Marshal(text)
	return string(written)
}

// okMessage is the OK a relay answers an event with.
func okMessage(id string, accepted bool, text string) string {
	return `["OK",` + Quoted(id) + `,` + strconv.FormatBool(accepted) + `,` + Quoted(text) + `]`
}

// ToldStore is a monitor's told store in memory: it starts with what an earlier run of a monitor told, which Load
// gives, and holds what each Save keeps, failing the saves a test scripts. Make one with NewToldStore.
type ToldStore struct {
	lock  sync.Mutex
	told  map[string]monitor.State
	fails []bool // whether each Save fails, in order; saves past its end succeed
	saves int
}

// NewToldStore makes a told store that holds told, as an earlier run left it, nil meaning nothing, and fails the
// saves fails scripts, in order.
func NewToldStore(told map[string]monitor.State, fails ...bool) *ToldStore {
	return &ToldStore{told: maps.Clone(told), fails: fails}
}

// Load gives a copy of what the store holds.
func (s *ToldStore) Load() (map[string]monitor.State, error) {
	return s.Told(), nil
}

// Save keeps a copy of told in place of what the store held, unless the test scripted this save to fail.
func (s *ToldStore) Save(told map[string]monitor.State) error {
	s.lock.Lock()
	defer s.lock.Unlock()
	save := s.saves
	s.saves++
	if save < len(s.fails) && s.fails[save] {
		return errors.New("the told store is down")
	}
	s.told = maps.Clone(told)
	return nil
}

// Told is a copy of what the store holds, empty and never nil when it holds nothing.
func (s *ToldStore) Told() map[string]monitor.State {
	s.lock.Lock()
	defer s.lock.Unlock()
	told := make(map[string]monitor.State, len(s.told))
	maps.Copy(told, s.told)
	return told
}

// PushKey is the key of the tests' push relays, made from test words, which no relay holds.
func PushKey() pushenvtest.Key {
	return pushenvtest.NewKey(1, "monitor test push relay key")
}

// PushLabels are the labels of the tests' push relays: test words, which no relay uses.
func PushLabels() pushenv.Labels {
	return pushenv.Labels{Request: []byte("test-push/v1/request"), Answer: []byte("test-push/v1/answer")}
}

// PushRelay is a push relay in the test's process: it opens each request with PushKey and PushLabels, as a push relay
// does, records its operation in Ops, and answers with Answer sealed for it; or with Status alone when Status isn't
// 200, or with Raw when Raw isn't nil.
type PushRelay struct {
	// Status is the status it answers with.
	Status int
	// Answer is the JSON it seals as its answer, when Status is 200 and Raw is nil.
	Answer string
	// Raw, when not nil, is the body it answers with, as it is.
	Raw []byte
	// Ops receives the operation of each request it opens, while it has room: Handler makes it.
	Ops chan string
}

// Serve serves the push relay on loopback until the test ends, and gives its URL.
func (p *PushRelay) Serve(t testing.TB) string {
	t.Helper()
	server := httptest.NewServer(p.Handler())
	t.Cleanup(server.Close)
	return server.URL + "/push/v1"
}

// Handler answers the push relay's requests, at whatever URL it's served, and makes its Ops.
func (p *PushRelay) Handler() http.Handler {
	p.Ops = make(chan string, 8)
	relay := pushenvtest.NewRelay(PushLabels(), PushKey())
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		body, _ := io.ReadAll(r.Body)
		opened, err := relay.Open(body)
		var fields struct {
			ID string `json:"id"`
			Op string `json:"op"`
		}
		if err != nil || json.Unmarshal(opened.JSON, &fields) != nil {
			w.WriteHeader(http.StatusBadRequest)
			return
		}
		select {
		case p.Ops <- fields.Op:
		default:
		}
		if p.Status != http.StatusOK || p.Raw != nil {
			w.WriteHeader(p.Status)
			_, _ = w.Write(p.Raw)
			return
		}
		var id pushenv.RequestID
		decoded, _ := base64.RawURLEncoding.DecodeString(fields.ID)
		copy(id[:], decoded)
		sealed, err := opened.SealAnswer([]byte(p.Answer), id, testkit.Random("monitor test answers"))
		if err != nil {
			w.WriteHeader(http.StatusInternalServerError)
			return
		}
		_, _ = w.Write(sealed)
	})
}

// Reach is how a client connects to a server ServeTLS serves, whatever host its URL names: the address it dials in
// that host's place, and TLS settings that trust the server's certificate alone.
type Reach struct {
	// Address is the server's address on loopback, host and port.
	Address string
	// TLS trusts the server's certificate, checked against the name it gives.
	TLS *tls.Config
}

// NewReach is how a client connects to the server at address whose certificate is certificate, as ServeTLS gives
// them: for a test that hands them to another process.
func NewReach(address string, certificate *x509.Certificate) Reach {
	roots := x509.NewCertPool()
	roots.AddCert(certificate)
	return Reach{Address: address, TLS: &tls.Config{RootCAs: roots, ServerName: certificateName}}
}

// Dial connects to the server, whatever address it's asked for, as ws.DialOptions' NetDial and an HTTP transport's
// DialContext dial.
func (r Reach) Dial(ctx context.Context, network, _ string) (net.Conn, error) {
	return (&net.Dialer{}).DialContext(ctx, network, r.Address)
}

// Transport is an HTTP transport that reaches the server for every request. The test closes its idle connections
// when it ends.
func (r Reach) Transport() *http.Transport {
	return &http.Transport{TLSClientConfig: r.TLS, DialContext: r.Dial}
}

// ServeTLS serves handler over TLS on loopback until the test ends, and gives the Reach that connects a client to it,
// and its certificate.
func ServeTLS(t testing.TB, handler http.Handler) (Reach, *x509.Certificate) {
	t.Helper()
	server := httptest.NewUnstartedServer(handler)
	server.StartTLS()
	t.Cleanup(server.Close)
	return NewReach(server.Listener.Addr().String(), server.Certificate()), server.Certificate()
}
