package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"net/http"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// oneListener is a listener that gives one connection, then waits until it's closed.
type oneListener struct {
	conn   net.Conn
	once   sync.Once
	closed chan struct{}
}

// Accept gives the connection the first time, and then waits until the listener is closed.
func (l *oneListener) Accept() (net.Conn, error) {
	var given net.Conn
	l.once.Do(func() { given = l.conn })
	if given != nil {
		return given, nil
	}
	<-l.closed
	return nil, net.ErrClosed
}

// Close closes the listener.
func (l *oneListener) Close() error {
	select {
	case <-l.closed:
	default:
		close(l.closed)
	}
	return nil
}

// Addr is the listener's address, which names nothing.
func (l *oneListener) Addr() net.Addr {
	return l.conn.LocalAddr()
}

// pipedRelay is how a publisher dials a relay at the end of an in-memory connection, which answers the event it's
// sent with answer, and no network: each dial gets a connection of its own.
func pipedRelay(t *testing.T, answer func(conn *ws.Conn, event nostr.Event)) ws.DialOptions {
	t.Helper()
	options := ws.Options{MaxMessage: 1 << 16}
	return ws.DialOptions{Options: options, NetDial: func(context.Context, string, string) (net.Conn, error) {
		client, server := net.Pipe()
		listener := &oneListener{conn: server, closed: make(chan struct{})}
		go func() {
			_ = http.Serve(listener, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				defer listener.Close()
				conn, err := ws.Accept(w, r, options)
				if err != nil {
					return
				}
				_, data, err := conn.Read()
				var message []json.RawMessage
				if err != nil || json.Unmarshal(data, &message) != nil || len(message) != 2 {
					return
				}
				event, err := nostr.ParseEvent(message[1])
				if err != nil {
					return
				}
				answer(conn, event)
				_ = conn.Close(ws.NormalClosure, "", time.Now().Add(time.Second))
			}))
		}()
		return client, nil
	}}
}

// okFor is the relay's OK for the event id, taken or not, with its message.
func okFor(id string, accepted bool, message string) []byte {
	return fmt.Appendf(nil, `["OK",%q,%t,%q]`, id, accepted, message)
}

// TestTheRelaysAnswerToAPublishIsRead: a publish sends the event and reads the relay's answer to it, passing over
// what the relay says of other events: taken, or a duplicate of one it holds, is done; a refusal for good, such as a
// ban, is a refused, which names the refusal's prefix and none of its words; a refusal for now, a rate limit or the
// relay's own failure, is an error to try again on; and a connection that ends before an answer is one too.
func TestTheRelaysAnswerToAPublishIsRead(t *testing.T) {
	event, err := nostrtest.NewSigner("publisher").Sign(context.Background(), nostr.Event{CreatedAt: start.Unix(),
		Kind: 1059, Tags: [][]string{}, Content: "sealed"})
	if err != nil {
		t.Fatal(err)
	}
	tests := []struct {
		name      string
		answer    func(conn *ws.Conn, event nostr.Event)
		taken     bool
		refusedAs string // the refused's prefix; empty for none
	}{
		{"taken", func(conn *ws.Conn, e nostr.Event) {
			_ = conn.Write(ws.Text, okFor(fmt.Sprintf("%064x", 1), false, "blocked: another's"))
			_ = conn.Write(ws.Text, []byte(`["NOTICE","hello"]`))
			_ = conn.Write(ws.Text, okFor(e.ID, true, ""))
		}, true, ""},
		{"a duplicate", func(conn *ws.Conn, e nostr.Event) {
			_ = conn.Write(ws.Text, okFor(e.ID, false, "duplicate: have it"))
		}, true, ""},
		{"a ban", func(conn *ws.Conn, e nostr.Event) {
			_ = conn.Write(ws.Text, okFor(e.ID, false, "blocked: the words of a ban"))
		}, false, "blocked"},
		{"a refusal with no prefix", func(conn *ws.Conn, e nostr.Event) {
			_ = conn.Write(ws.Text, okFor(e.ID, false, "no thanks"))
		}, false, "other"},
		{"a rate limit", func(conn *ws.Conn, e nostr.Event) {
			_ = conn.Write(ws.Text, okFor(e.ID, false, "rate-limited: slow down"))
		}, false, ""},
		{"no answer", func(conn *ws.Conn, _ nostr.Event) {
			_ = conn.Close(ws.NormalClosure, "", time.Now().Add(time.Second))
		}, false, ""},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			p := socketPublisher{url: "ws://[::1]:7777/", dial: pipedRelay(t, tc.answer), clock: systemClock{},
				wait: publishWait}
			err := p.Publish(context.Background(), event)
			refusal, isRefused := errors.AsType[refused](err)
			switch {
			case tc.taken && err != nil:
				t.Fatalf("Publish = %v, want it taken", err)
			case !tc.taken && err == nil:
				t.Fatal("Publish took what the relay didn't")
			case tc.refusedAs != "" && (!isRefused || string(refusal) != tc.refusedAs):
				t.Fatalf("Publish = %v, want refused as %q", err, tc.refusedAs)
			case tc.refusedAs == "" && isRefused:
				t.Fatalf("Publish = %v, a refusal for good; want one to try again on", err)
			}
			if err != nil && strings.Contains(err.Error(), "words of a ban") {
				t.Errorf("the error %q holds the relay's words", err)
			}
		})
	}
}
