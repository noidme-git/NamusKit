package main

import (
	"context"
	"errors"
	"strings"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// publisher publishes the events the worker writes to the relay, such as a reporter's update.
type publisher interface {
	// Publish sends event to the relay and returns once the relay has taken it. It returns a refused for an event the
	// relay refuses for good, and another error when the relay can't be reached, or refused it for now, as when it
	// limits the worker's rate, so the worker tries again later.
	Publish(ctx context.Context, event nostr.Event) error
}

// refused is the relay's refusal of an event the worker published, which publishing it again doesn't mend: its OK's
// machine-readable prefix, such as "blocked" or "invalid", never the rest of its message, which may echo what it
// refused.
type refused string

// Error renders the refusal.
func (r refused) Error() string {
	return "the relay refused the event: " + string(r)
}

// errNoAnswer is a relay whose connection ended before it answered an event the worker published.
var errNoAnswer = errors.New("the relay's connection ended before it answered")

// socketPublisher publishes over the relay's socket: on a connection of its own for each event, which it closes once
// the relay has answered, or once wait has passed, on clock.
type socketPublisher struct {
	url   string
	dial  ws.DialOptions
	clock ws.Clock
	wait  time.Duration
}

// closeWait is how long a publisher waits for the relay to answer its close before it drops the connection.
const closeWait = 5 * time.Second

// Publish sends event as an EVENT message and reads the relay's messages until its OK for the event: taken, or a
// duplicate of one it holds, is done; a refusal is a refused, but a relay that limits the worker's rate or failed
// on its own side, which is an error to try again on.
func (p socketPublisher) Publish(ctx context.Context, event nostr.Event) error {
	message, err := nostr.EventMessage(event)
	if err != nil {
		return err
	}
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	conn, err := ws.Dial(ctx, p.url, p.dial)
	if err != nil {
		return err
	}
	// The connection closes when the publish is done, or when its wait passes, which ends a read that's waiting.
	go func() {
		select {
		case <-ctx.Done():
		case <-p.clock.After(p.wait):
		}
		_ = conn.Close(ws.NormalClosure, "", p.clock.Now().Add(closeWait))
	}()
	if err := conn.Write(ws.Text, message); err != nil {
		return err
	}
	for {
		_, data, err := conn.Read()
		if err != nil {
			return errors.Join(errNoAnswer, err)
		}
		answer, err := nostr.ParseRelayMessage(data)
		if err != nil || answer.Type != nostr.MessageOK || answer.EventID != event.ID {
			continue
		}
		prefix := prefixOf(answer.Text)
		switch {
		case answer.Accepted, prefix == "duplicate":
			return nil
		case prefix == "rate-limited" || prefix == "error":
			return errors.New("the relay refused the event for now: " + prefix)
		}
		return refused(prefix)
	}
}

// prefixOf is the machine-readable prefix of an OK's message, as NIP-01 lists them, or "other" for a message that
// starts with none of them, so no other text of the relay's reaches an error.
func prefixOf(text string) string {
	prefix, _, _ := strings.Cut(text, ":")
	switch prefix {
	case "duplicate", "pow", "blocked", "rate-limited", "invalid", "restricted", "mute", "error", "auth-required":
		return prefix
	}
	return "other"
}
