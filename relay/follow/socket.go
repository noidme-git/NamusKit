package follow

import (
	"cmp"
	"context"
	"fmt"
	"iter"
	"math"
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// DefaultPing is how long a socket source's read waits between pings, and for each pong, when SocketOptions don't
// say.
const DefaultPing = 30 * time.Second

// subscription is the ID a socket source's reads subscribe by: each read is a connection of its own, so one ID
// serves them all.
const subscription = "follow"

// subscriptionOverhead is how much longer a relay's message of an event to a read, ["EVENT","follow",e], is than the
// message the relay took the event in, ["EVENT",e]: the ID, its two quotes and a comma, as JSON writes the ID's plain
// letters as they are.
const subscriptionOverhead = int64(len(subscription) + 3)

// SocketOptions say how a socket source reaches its relay.
type SocketOptions struct {
	// Dial is how each read's connection opens and waits: MaxMessage, the relay's max_message_length, which it must
	// give, and to which the source adds what its subscription ID adds to each event the relay sends it; the clock
	// its waits and pings are timed on, nil meaning the system's; Random, which keys each handshake and masks the
	// frames sent, nil meaning crypto/rand; and the TLS and dialer of a wss:// URL. Reads run at once, each on a
	// connection of its own that draws on the one clock and Random, so both must be safe for concurrent use, as the
	// system's clock and crypto/rand are.
	Dial ws.DialOptions
	// Ping is how long a read waits between pings, and for each pong, before it takes the relay as one that stopped
	// answering and ends with ws.ErrNoPong; zero means DefaultPing. A pong is read only after every message the relay
	// sent before it, so a reader that takes longer than Ping over those ends the read too. A follower takes each page
	// whole before it hands any of it on, and its queue takes the live read's events as they come, so handle's time
	// counts only in a second read whole, whose events it hands on as they come: there, handing on those the relay
	// sent before a pong must take less than Ping.
	Ping time.Duration
}

// SocketSource is a relay a follower reads over a WebSocket, with NIP-01's REQ and CLOSE, such as a relay's own port
// on loopback, read without the gate in front of it. Each read is a connection of its own, which ends when the read
// does: a stored read sends its filter in a REQ, gives the events the relay sends until EOSE, then sends CLOSE; a
// live read sends its filter with a limit of 0, so the relay sends no stored event, drops any it sends all the same,
// returns at EOSE, and gives the events that follow. A read ends with ErrRelayClosed when the relay sends CLOSED,
// ErrRelayMessage when it sends a message that doesn't read, and the connection's error when that fails, as ws
// gives it; and it ignores a NOTICE, another subscription's messages and a message of another label. Each refusal of
// a URL that ws.Dial gives comes from each read. It's a RawSource: RawEvents gives each event's JSON as the relay
// sent it. Several goroutines may use it at once.
type SocketSource struct {
	url  string
	dial ws.DialOptions
	ping time.Duration
}

// Why a socket source's read ends, besides its connection's errors.
const (
	// ErrRelayClosed is a read the relay ended with CLOSED. The error that wraps it names the reason's code when the
	// reason gives one NIP-01 lists, and never repeats the relay's words.
	ErrRelayClosed Error = "follow: the relay closed the read"
	// ErrRelayMessage is a message from the relay that isn't one NIP-01 gives: binary, or text nostr doesn't read.
	// The error that wraps it gives nostr's refusal, which names JSON paths, never values.
	ErrRelayMessage Error = "follow: the relay sent a message that doesn't read"
)

// NewSocketSource makes a source of the relay at url, ws:// on loopback or wss://, as ws.Dial takes it. It returns
// ErrOptions for options without a message limit, or with a ping below zero.
func NewSocketSource(url string, opts SocketOptions) (*SocketSource, error) {
	if opts.Dial.MaxMessage <= 0 || opts.Ping < 0 {
		return nil, ErrOptions
	}
	// The relay's max_message_length bounds the messages it takes, ["EVENT",e] among them, not what it sends a read.
	opts.Dial.MaxMessage += min(subscriptionOverhead, math.MaxInt64-opts.Dial.MaxMessage)
	if opts.Dial.Clock == nil {
		opts.Dial.Clock = systemClock{}
	}
	return &SocketSource{url: url, dial: opts.Dial, ping: cmp.Or(opts.Ping, DefaultPing)}, nil
}

// Events reads the events f matches, as Source says, over a connection of the read's own.
func (s *SocketSource) Events(ctx context.Context, f nostr.Filter, live bool) (iter.Seq2[nostr.Event, error], error) {
	return eventsOf(s.RawEvents(ctx, f, live))
}

// RawEvents reads the events f matches as Events does, and gives each with its JSON as the relay sent it.
func (s *SocketSource) RawEvents(ctx context.Context, f nostr.Filter, live bool) (iter.Seq2[Raw, error], error) {
	if live {
		none := int64(0)
		f.Limit = &none
	}
	request, err := nostr.RequestMessage(subscription, f)
	if err != nil {
		return nil, err
	}
	conn, err := ws.Dial(ctx, s.url, s.dial)
	if err != nil {
		return nil, err
	}
	read := &socketRead{conn: conn, clock: s.dial.Clock, closeWait: cmp.Or(s.dial.CloseWait, ws.DefaultCloseWait),
		stop: make(chan struct{}), pinged: make(chan struct{})}
	go read.keepAlive(s.ping)
	read.unwatch = context.AfterFunc(ctx, read.end)
	if err := conn.Write(ws.Text, request); err != nil {
		read.finish()
		return nil, read.why(ctx, err)
	}
	if live {
		if err := read.awaitStoredEnd(ctx); err != nil {
			read.finish()
			return nil, err
		}
	}
	return read.events(ctx, live), nil
}

// socketRead is one read's connection.
type socketRead struct {
	conn      *ws.Conn
	clock     ws.Clock
	closeWait time.Duration
	stop      chan struct{} // closed as the read ends, which stops its pings
	pinged    chan struct{} // closed once its pings have stopped
	unwatch   func() bool   // stops watching the read's context, which ends the read when it ends
	ending    sync.Once
}

// awaitStoredEnd reads a live read's messages until EOSE, dropping the stored events the relay sends before it.
func (r *socketRead) awaitStoredEnd(ctx context.Context) error {
	for {
		message, _, err := r.next()
		switch {
		case err != nil:
			return r.why(ctx, err)
		case message.Type == nostr.MessageClosed:
			return closedBy(message.Text)
		case message.Type == nostr.MessageEndOfStored:
			return nil
		}
	}
}

// events gives the read's events, until EOSE ends a stored read, or until the read breaks.
func (r *socketRead) events(ctx context.Context, live bool) iter.Seq2[Raw, error] {
	return func(yield func(Raw, error) bool) {
		defer r.finish()
		for {
			message, event, err := r.next()
			switch {
			case err != nil:
				yield(Raw{}, r.why(ctx, err))
				return
			case message.Type == nostr.MessageClosed:
				yield(Raw{}, closedBy(message.Text))
				return
			case message.Type == nostr.MessageEndOfStored:
				if !live {
					return
				}
			case !yield(Raw{Event: message.Event, JSON: event}, nil):
				return
			}
		}
	}
}

// next reads the next message about the read's subscription: an EVENT, with its event's JSON as the relay sent it,
// an EOSE or a CLOSED.
func (r *socketRead) next() (nostr.RelayMessage, []byte, error) {
	for {
		kind, data, err := r.conn.Read()
		if err != nil {
			return nostr.RelayMessage{}, nil, err
		}
		if kind != ws.Text {
			return nostr.RelayMessage{}, nil, fmt.Errorf("%w: a binary message", ErrRelayMessage)
		}
		message, event, err := nostr.ParseRelayMessageStored(data)
		if err != nil {
			return nostr.RelayMessage{}, nil, fmt.Errorf("%w: %w", ErrRelayMessage, err)
		}
		switch message.Type {
		case nostr.MessageEvent, nostr.MessageEndOfStored, nostr.MessageClosed:
			if message.Subscription == subscription {
				return message, event, nil
			}
		}
	}
}

// keepAlive pings the relay every interval while the read lasts. A pong that doesn't come within the interval drops
// the connection, which ends the read with ws.ErrNoPong.
func (r *socketRead) keepAlive(interval time.Duration) {
	defer close(r.pinged)
	for {
		select {
		case <-r.stop:
			return
		case <-r.clock.After(interval):
		}
		if err := r.conn.Ping(r.clock.Now().Add(interval)); err != nil {
			return
		}
	}
}

// finish ends the read from its own goroutine, as its range ends or it fails, and stops watching its context.
func (r *socketRead) finish() {
	r.unwatch()
	r.end()
}

// end ends the read, once, whoever calls first: finish, or the read's context ending. It stops the pings, sends
// CLOSE, which is small enough never to wait on the relay, closes the connection, and returns once the pings have
// stopped.
func (r *socketRead) end() {
	r.ending.Do(func() {
		close(r.stop)
		if closing, err := nostr.CloseMessage(subscription); err == nil {
			_ = r.conn.Write(ws.Text, closing)
		}
		_ = r.conn.Close(ws.NormalClosure, "", r.clock.Now().Add(r.closeWait))
		<-r.pinged
	})
}

// why is the error a read ends with: its context's, once that has ended, as the read was ended for it; or else err.
func (r *socketRead) why(ctx context.Context, err error) error {
	if ctx.Err() != nil {
		return ctx.Err()
	}
	return err
}

// closedBy is the error of a read the relay ended with CLOSED and text: ErrRelayClosed, with the reason's code when
// it gives one NIP-01 lists, never the relay's words.
func closedBy(text string) error {
	if reason, err := nostr.ParseReason(text); err == nil {
		return fmt.Errorf("%w: %s", ErrRelayClosed, reason.Code)
	}
	return ErrRelayClosed
}
