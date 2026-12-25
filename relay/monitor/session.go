package monitor

import (
	"cmp"
	"context"
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// subscription is the ID a session's reads subscribe by: each read is the only one on its connection.
const subscription = "monitor"

// DefaultLifetime is how long a canary event lives when a Relay doesn't say: its expiration (NIP-40) is this long
// after it's made.
const DefaultLifetime = 10 * time.Minute

// Relay is how canaries and notifiers reach a relay, or a gate in front of one: its URL, how each connection opens,
// and the key they sign their events and logins with.
type Relay struct {
	// URL is the relay's ws:// URL on loopback, or its wss:// URL, as ws.Dial takes it, and as a login names it.
	URL string
	// Dial is how each connection opens: MaxMessage, the largest message a canary reads, which it must give; the
	// clock, which also dates the events a canary signs, nil meaning the system's; and the TLS and dialer of a
	// wss:// URL.
	Dial ws.DialOptions
	// Signer signs the events a canary writes and the logins it makes: the monitor's own key.
	Signer nostr.Signer
	// Lifetime is how long a canary event lives; zero means DefaultLifetime.
	Lifetime time.Duration
}

// check refuses a Relay no connection can be made with, before any is tried: one with no message limit or signer, a
// lifetime below zero, or a URL ws.CheckURL refuses.
func (r Relay) check() error {
	if r.Dial.MaxMessage <= 0 || r.Signer == nil || r.Lifetime < 0 || ws.CheckURL(r.URL) != nil {
		return ErrOptions
	}
	return nil
}

// clock is the time the relay's connections wait on, which dates a canary's events too.
func (r Relay) clock() Clock {
	if r.Dial.Clock == nil {
		return systemClock{}
	}
	return r.Dial.Clock
}

// lifetime is how long a canary event lives.
func (r Relay) lifetime() time.Duration {
	return cmp.Or(r.Lifetime, DefaultLifetime)
}

// session is one connection to a relay, or to a gate in front of one, as a canary or a notifier holds it: it publishes
// events, reads stored ones, and logs in (NIP-42) with the relay's signer when the relay asks. One goroutine uses it
// at a time.
type session struct {
	conn      *ws.Conn
	relay     Relay
	clock     Clock
	closeWait time.Duration
	challenge string // the relay's last AUTH challenge; empty until one comes
	loggedIn  bool
	unwatch   func() bool
	ending    sync.Once
}

// open connects to relay, for a session that ends when ctx does or when it's closed.
func open(ctx context.Context, relay Relay) (*session, error) {
	conn, err := ws.Dial(ctx, relay.URL, relay.Dial)
	if err != nil {
		return nil, failed("the relay took no connection", err)
	}
	s := &session{conn: conn, relay: relay, clock: relay.clock(),
		closeWait: cmp.Or(relay.Dial.CloseWait, ws.DefaultCloseWait)}
	s.unwatch = context.AfterFunc(ctx, s.end)
	return s, nil
}

// close ends the session from its own goroutine, and stops watching its context.
func (s *session) close() {
	s.unwatch()
	s.end()
}

// end closes the connection, once, whoever calls first: close, or the session's context ending, which ends a read
// that waits.
func (s *session) end() {
	s.ending.Do(func() {
		_ = s.conn.Close(ws.NormalClosure, "", s.clock.Now().Add(s.closeWait))
	})
}

// next reads the relay's next message, and keeps an AUTH's challenge for a login.
func (s *session) next() (nostr.RelayMessage, error) {
	kind, data, err := s.conn.Read()
	if err != nil {
		return nostr.RelayMessage{}, failed("the connection ended", err)
	}
	if kind != ws.Text {
		return nostr.RelayMessage{}, failed("the relay sent a message that doesn't read", nil)
	}
	message, err := nostr.ParseRelayMessage(data)
	if err != nil {
		return nostr.RelayMessage{}, failed("the relay sent a message that doesn't read", err)
	}
	if message.Type == nostr.MessageChallenge {
		s.challenge = message.Challenge
	}
	return message, nil
}

// send writes a message the session made, or fails with what made it fail.
func (s *session) send(message []byte, err error) error {
	if err != nil {
		return failed("the monitor made a message no relay reads", err)
	}
	if err := s.conn.Write(ws.Text, message); err != nil {
		return failed("the connection ended", err)
	}
	return nil
}

// publish sends event, and returns the relay's OK for it. When the relay asks for a login first (auth-required) and
// the session hasn't logged in, it logs in and sends the event again, once.
func (s *session) publish(ctx context.Context, event nostr.Event) (nostr.RelayMessage, error) {
	for {
		if err := s.send(nostr.EventMessage(event)); err != nil {
			return nostr.RelayMessage{}, err
		}
		answer, err := s.answer(event.ID)
		if err != nil || answer.Accepted || s.loggedIn || !asksForLogin(answer.Text) {
			return answer, err
		}
		if err := s.login(ctx); err != nil {
			return nostr.RelayMessage{}, err
		}
	}
}

// answer reads the relay's messages until its OK for the event with id.
func (s *session) answer(id string) (nostr.RelayMessage, error) {
	for {
		message, err := s.next()
		if err != nil || message.Type == nostr.MessageOK && message.EventID == id {
			return message, err
		}
	}
}

// login logs in over the relay's challenge (NIP-42), waiting for one if none has come, with a login event the
// relay's signer signs. It fails when the relay refuses the login.
func (s *session) login(ctx context.Context) error {
	for s.challenge == "" {
		if _, err := s.next(); err != nil {
			return err
		}
	}
	login, err := s.relay.Signer.Sign(ctx, nostr.LoginEvent(s.relay.URL, s.challenge, s.clock.Now().Unix()))
	if err != nil {
		return failed("the monitor's key signed no login", err)
	}
	if err := s.send(nostr.LoginMessage(login)); err != nil {
		return err
	}
	answer, err := s.answer(login.ID)
	switch {
	case err != nil:
		return err
	case !answer.Accepted:
		return failed("the relay refused the login"+codeOf(answer.Text), nil)
	}
	s.loggedIn = true
	return nil
}

// query reads the stored events filter matches, until the relay's EOSE, then ends the request. When the relay asks
// for a login first and the session hasn't logged in, it logs in and asks again, once.
func (s *session) query(ctx context.Context, filter nostr.Filter) ([]nostr.Event, error) {
	for {
		if err := s.send(nostr.RequestMessage(subscription, filter)); err != nil {
			return nil, err
		}
		events, closed, err := s.stored()
		switch {
		case err != nil:
			return nil, err
		case closed == nil:
			return events, s.send(nostr.CloseMessage(subscription))
		case s.loggedIn || !asksForLogin(closed.Text):
			return nil, failed("the relay closed the request"+codeOf(closed.Text), nil)
		}
		if err := s.login(ctx); err != nil {
			return nil, err
		}
	}
}

// stored reads a request's events until EOSE, or the CLOSED that ends it.
func (s *session) stored() ([]nostr.Event, *nostr.RelayMessage, error) {
	var events []nostr.Event
	for {
		message, err := s.next()
		if err != nil {
			return nil, nil, err
		}
		if message.Subscription != subscription {
			continue
		}
		switch message.Type {
		case nostr.MessageEvent:
			events = append(events, message.Event)
		case nostr.MessageEndOfStored:
			return events, nil, nil
		case nostr.MessageClosed:
			return nil, &message, nil
		}
	}
}

// asksForLogin reports whether a relay's reason asks the client to log in first (NIP-42's auth-required).
func asksForLogin(text string) bool {
	reason, err := nostr.ParseReason(text)
	return err == nil && reason.Code == nostr.CodeCredentialRequired
}

// codeOf is a reason's code, as words to end a failure with: " (blocked)", or " (no reason a client reads)" for text
// that isn't a reason. A reason's words are the relay's own, and stay out of alerts.
func codeOf(text string) string {
	reason, err := nostr.ParseReason(text)
	if err != nil {
		return " (no reason a client reads)"
	}
	return " (" + string(reason.Code) + ")"
}

// failure is a check's error: fixed words that say what went wrong, which alerts carry, over the error that made it,
// which errors.Is and errors.As reach and nothing renders.
type failure struct {
	words string
	err   error
}

// failed is a failure of words, over err, which may be nil.
func failed(words string, err error) error {
	return failure{words: words, err: err}
}

// Error is the failure's words alone.
func (f failure) Error() string {
	return f.words
}

// Unwrap is the error that made the failure.
func (f failure) Unwrap() error {
	return f.err
}
