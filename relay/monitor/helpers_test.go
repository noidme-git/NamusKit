package monitor_test

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"slices"
	"strconv"
	"strings"
	"sync"
	"testing"

	"github.com/noidme-git/NamusKit/relay/monitor"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// maxMessage is the longest message the tests' relays and canaries read.
const maxMessage = 1 << 16

// monitorKey signs the tests' canary events and logins: the monitor's own key.
func monitorKey() nostrtest.Signer {
	return nostrtest.NewSigner("monitor")
}

// fakeRelay is a relay in the test's process, on loopback, that answers NIP-01's EVENT, REQ and CLOSE and NIP-42's
// AUTH, as a relay does, and serves its information document (NIP-11) at the same URL. It verifies each event, keeps
// those it takes, and gives a REQ the kept events its filter matches, then EOSE. The test sets it up before it serves.
type fakeRelay struct {
	url, documentURL string

	// challenge, when not empty, is sent in an AUTH on each connection, and then the relay takes events and requests
	// only once the connection has logged in over it.
	challenge string
	// refusals are the reasons the relay refuses each kind with.
	refusals map[nostr.Kind]string
	// forgets takes events without keeping them, as a store that lost them.
	forgets bool
	// document is the information document it serves.
	document string
	// documentStatus is the status it serves its document with; zero means 200.
	documentStatus int
	// refusesLogins refuses every login, as a gate refuses a banned key.
	refusesLogins bool
	// filters receives each REQ's filter, as the relay takes it.
	filters chan nostr.Filter
	// indexes, when not nil, is the relay whose events this one gives a REQ too, as a search relay gives what it
	// indexed of the relay it follows.
	indexes *fakeRelay

	lock   sync.Mutex
	kept   []nostr.Event
	logins []nostr.Event
}

// newFakeRelay makes a relay that takes every kind, asks for no login and serves a document with the name "Test
// relay"; the test changes what it needs, then calls serve.
func newFakeRelay() *fakeRelay {
	return &fakeRelay{refusals: map[nostr.Kind]string{}, document: `{"name":"Test relay","supported_nips":[1,11,42]}`,
		filters: make(chan nostr.Filter, 64)}
}

// serve starts serving the relay on loopback until the test ends.
func (r *fakeRelay) serve(t *testing.T) *fakeRelay {
	t.Helper()
	server := httptest.NewServer(r.handler(t))
	t.Cleanup(server.Close)
	r.documentURL = server.URL
	r.url = "ws" + strings.TrimPrefix(server.URL, "http")
	return r
}

// handler answers the relay's requests, at whatever URL it's served: a GET for its document, and its socket. A login
// must name the relay's url, which a test that serves the handler itself sets.
func (r *fakeRelay) handler(t *testing.T) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, req *http.Request) {
		if req.Header.Get("Upgrade") == "" {
			r.serveDocument(w, req)
			return
		}
		conn, err := ws.Accept(w, req, ws.Options{MaxMessage: maxMessage, Clock: testkit.NewManualClock(start())})
		if err != nil {
			t.Errorf("the relay took no connection: %v", err)
			return
		}
		r.answer(conn)
	})
}

// serveDocument serves the information document to a GET that asks for it.
func (r *fakeRelay) serveDocument(w http.ResponseWriter, req *http.Request) {
	if req.Method != http.MethodGet || req.Header.Get("Accept") != "application/nostr+json" {
		http.Error(w, "not a request for the document", http.StatusBadRequest)
		return
	}
	w.Header().Set("Content-Type", "application/nostr+json")
	if r.documentStatus != 0 {
		w.WriteHeader(r.documentStatus)
	}
	_, _ = w.Write([]byte(r.document))
}

// answer answers one connection's messages until it ends.
func (r *fakeRelay) answer(conn *ws.Conn) {
	loggedIn := r.challenge == ""
	if !loggedIn {
		send(conn, `["AUTH",`+quoted(r.challenge)+`]`)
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
func (r *fakeRelay) login(conn *ws.Conn, raw json.RawMessage) bool {
	event, err := nostr.ParseEvent(raw)
	if err != nil {
		return false
	}
	ok := event.Verify() == nil && event.Kind == nostr.LoginKind &&
		slices.Equal(event.TagValues("relay"), []string{r.url}) &&
		slices.Equal(event.TagValues("challenge"), []string{r.challenge})
	switch {
	case !ok:
		send(conn, okMessage(event.ID, false, "auth-required: not a login over this connection's challenge"))
		return false
	case r.refusesLogins:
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
func (r *fakeRelay) take(conn *ws.Conn, raw json.RawMessage, loggedIn bool) {
	event, err := nostr.ParseEvent(raw)
	switch {
	case err != nil:
		return
	case event.Verify() != nil:
		send(conn, okMessage(event.ID, false, "invalid: the signature doesn't verify"))
	case !loggedIn:
		send(conn, okMessage(event.ID, false, "auth-required: log in to publish"))
	case r.refusals[event.Kind] != "":
		send(conn, okMessage(event.ID, false, r.refusals[event.Kind]))
	default:
		r.lock.Lock()
		if !r.forgets {
			r.kept = append(r.kept, event)
		}
		r.lock.Unlock()
		send(conn, okMessage(event.ID, true, ""))
	}
}

// request answers a REQ with the kept events its first filter matches, and those of the relay it indexes, then EOSE;
// or with CLOSED when the connection hasn't logged in and the relay asks for logins.
func (r *fakeRelay) request(conn *ws.Conn, values []json.RawMessage, loggedIn bool) {
	var subscription string
	if len(values) < 3 || json.Unmarshal(values[1], &subscription) != nil {
		return
	}
	if !loggedIn {
		send(conn, `["CLOSED",`+quoted(subscription)+`,"auth-required: log in to read"]`)
		return
	}
	filter, err := nostr.ParseFilter(values[2])
	if err != nil {
		send(conn, `["CLOSED",`+quoted(subscription)+`,"invalid: a filter that doesn't read"]`)
		return
	}
	r.filters <- filter
	given := r.events()
	if r.indexes != nil {
		given = append(given, r.indexes.events()...)
	}
	for _, event := range given {
		if filter.Matches(event) {
			written, _ := event.MarshalJSON()
			send(conn, `["EVENT",`+quoted(subscription)+`,`+string(written)+`]`)
		}
	}
	send(conn, `["EOSE",`+quoted(subscription)+`]`)
}

// keep has the relay keep events, as if they had arrived, as a search relay indexes what it follows.
func (r *fakeRelay) keep(events ...nostr.Event) {
	r.lock.Lock()
	defer r.lock.Unlock()
	r.kept = append(r.kept, events...)
}

// events are the events the relay keeps.
func (r *fakeRelay) events() []nostr.Event {
	r.lock.Lock()
	defer r.lock.Unlock()
	return slices.Clone(r.kept)
}

// loggedIn are the logins the relay took.
func (r *fakeRelay) loggedIn() []nostr.Event {
	r.lock.Lock()
	defer r.lock.Unlock()
	return slices.Clone(r.logins)
}

// send writes message to conn, as a relay sends one.
func send(conn *ws.Conn, message string) {
	_ = conn.Write(ws.Text, []byte(message))
}

// quoted is text as a JSON string.
func quoted(text string) string {
	written, _ := json.Marshal(text)
	return string(written)
}

// okMessage is the OK a relay answers an event with.
func okMessage(id string, accepted bool, text string) string {
	return `["OK",` + quoted(id) + `,` + strconv.FormatBool(accepted) + `,` + quoted(text) + `]`
}

// relayOf is how the tests' canaries reach r: on c, signing with the monitor's key.
func relayOf(r *fakeRelay, c monitor.Clock) monitor.Relay {
	return monitor.Relay{URL: r.url, Dial: ws.DialOptions{Options: ws.Options{MaxMessage: maxMessage, Clock: c}},
		Signer: monitorKey()}
}

// checked runs canary's check once and gives its error.
func checked(canary monitor.Canary) error {
	return canary.Check(context.Background())
}
