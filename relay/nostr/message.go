package nostr

import (
	"encoding/json"
	"errors"
	"strings"

	"github.com/noidme-git/NamusKit/relay/strict"
)

// MessageType is the label a message between a client and a relay starts with (NIP-01).
type MessageType string

// The labels of the messages a relay sends a client that ParseRelayMessage reads.
const (
	// MessageEvent is an EVENT: an event a subscription asked for.
	MessageEvent MessageType = "EVENT"
	// MessageEndOfStored is an EOSE: a subscription's stored events have all been sent, and the events that follow
	// arrived after it began.
	MessageEndOfStored MessageType = "EOSE"
	// MessageClosed is a CLOSED: the relay ended a subscription, or refused it, and says why.
	MessageClosed MessageType = "CLOSED"
	// MessageNotice is a NOTICE: words for a person, about no subscription.
	MessageNotice MessageType = "NOTICE"
	// MessageOK is an OK: the relay's answer to an event the client sent, or to its login, which it took or refused,
	// and why.
	MessageOK MessageType = "OK"
	// MessageChallenge is an AUTH a relay sends: the challenge a client logs in over (NIP-42).
	MessageChallenge MessageType = "AUTH"
)

// valueCount is how many values a message of the label holds, its label among them, and whether ParseRelayMessage
// reads past its label.
func (t MessageType) valueCount() (int, bool) {
	switch t {
	case MessageOK:
		return 4, true
	case MessageEvent, MessageClosed:
		return 3, true
	case MessageEndOfStored, MessageNotice, MessageChallenge:
		return 2, true
	}
	return 0, false
}

// longestSubscription is how many bytes a subscription's ID takes at most (NIP-01).
const longestSubscription = 64

// RelayMessage is a message a relay sends a client (NIP-01), as ParseRelayMessage reads it.
type RelayMessage struct {
	// Type is the message's label. ParseRelayMessage reads the rest of an EVENT, an EOSE, a CLOSED, a NOTICE, an OK
	// and an AUTH, and gives a message of any other label by its label alone.
	Type MessageType
	// Subscription is the ID of the subscription an EVENT, an EOSE or a CLOSED is about.
	Subscription string
	// Event is an EVENT's event, read as ParseEvent reads one, and not verified.
	Event Event
	// EventID is the ID of the event an OK answers, as 64 lowercase hex digits.
	EventID string
	// Accepted is an OK's answer: true when the relay took the event, false when it refused it.
	Accepted bool
	// Text is a CLOSED's reason, or an OK's, which ParseReason reads when it follows NIP-01's prefix, or a NOTICE's
	// words. It's the relay's own text: a client shows it, or reads its code, and never logs it as it is.
	Text string
	// Challenge is an AUTH's challenge, which a client's login event names (LoginEvent).
	Challenge string
}

// ParseRelayMessage reads raw, one JSON array, as a message a relay sends, strictly: a label, then for an EVENT a
// subscription and an event, for an EOSE a subscription, for a CLOSED a subscription and a reason, for a NOTICE its
// words, for an OK an event's ID, true or false, and a reason, and for an AUTH a challenge, each as text but the
// event and OK's true or false, and nothing more. A subscription is from 1 to 64 bytes; an event's ID is 64
// lowercase hex digits; an event is read as ParseEvent reads one. A message of another label is read as far as its
// label, and given by it alone. A refusal is a strict.Errors: strict's own, NotAMessage for an array with no label or
// another count of values than its label's, NotASubscription, NotLowercaseHex for an OK's ID, or ParseEvent's
// refusals at their paths under the event's, as in $[2].kind.
func ParseRelayMessage(raw []byte) (RelayMessage, error) {
	message, _, err := parseRelayMessage(raw)
	return message, err
}

// ParseRelayMessageStored reads raw as ParseRelayMessage does, and gives an EVENT's event as the relay sent it as
// well: its JSON, byte for byte, which may differ from what the event's MarshalJSON writes in its spaces, its keys'
// order and its escapes, and which a relay that keeps what it reads serves again as it is (StoredEventMessage). The
// bytes are a copy, which raw's buffer may be filled again under. It gives none for a message of another label, or
// one it refuses.
func ParseRelayMessageStored(raw []byte) (RelayMessage, []byte, error) {
	return parseRelayMessage(raw)
}

// parseRelayMessage reads raw as ParseRelayMessage does, and gives an EVENT's event as the relay sent it, as
// ParseRelayMessageStored says.
func parseRelayMessage(raw []byte) (RelayMessage, []byte, error) {
	var values []json.RawMessage // strict.Decode copies each value's bytes as they're written
	if err := strict.Decode(raw, &values); err != nil {
		return RelayMessage{}, nil, err
	}
	var refusals strict.Collector
	if len(values) == 0 {
		refusals.Refuse("$", NotAMessage)
		return RelayMessage{}, nil, refusals.Err()
	}
	var message RelayMessage
	if !readText(values[0], "$[0]", (*string)(&message.Type), &refusals) {
		return RelayMessage{}, nil, refusals.Err()
	}
	count, isRead := message.Type.valueCount()
	switch {
	case !isRead:
		return RelayMessage{Type: message.Type}, nil, nil
	case len(values) != count:
		refusals.Refuse("$", NotAMessage)
		return RelayMessage{}, nil, refusals.Err()
	case message.Type == MessageNotice:
		readText(values[1], "$[1]", &message.Text, &refusals)
		return message, nil, refusals.Err()
	case message.Type == MessageChallenge:
		if !readText(values[1], "$[1]", &message.Challenge, &refusals) {
			return RelayMessage{}, nil, refusals.Err()
		}
		return message, nil, nil
	case message.Type == MessageOK:
		message, err := readOK(values, message, &refusals)
		return message, nil, err
	}
	if readText(values[1], "$[1]", &message.Subscription, &refusals) && !isSubscription(message.Subscription) {
		refusals.Refuse("$[1]", NotASubscription)
	}
	var stored []byte
	switch message.Type {
	case MessageEvent:
		event, err := ParseEvent(values[2])
		refuseUnder("$[2]", err, &refusals)
		message.Event, stored = event, values[2]
	case MessageClosed:
		readText(values[2], "$[2]", &message.Text, &refusals)
	}
	if err := refusals.Err(); err != nil {
		return RelayMessage{}, nil, err
	}
	return message, stored, nil
}

// readOK reads the rest of an OK, whose four values are values: the ID of the event it answers, true or false, and
// its reason.
func readOK(values []json.RawMessage, message RelayMessage, refusals *strict.Collector) (RelayMessage, error) {
	if readText(values[1], "$[1]", &message.EventID, refusals) && !isLowercaseHex(message.EventID, 64) {
		refusals.Refuse("$[1]", NotLowercaseHex)
	}
	refuseUnder("$[2]", strict.Decode(values[2], &message.Accepted), refusals)
	readText(values[3], "$[3]", &message.Text, refusals)
	if err := refusals.Err(); err != nil {
		return RelayMessage{}, err
	}
	return message, nil
}

// RequestMessage writes a REQ (NIP-01): a subscription's ID and its filters, as a client sends them. It refuses a
// subscription that's empty or over 64 bytes with NotASubscription, a request with no filter with NoFilter, and a
// filter MarshalJSON refuses with its refusal.
func RequestMessage(subscription string, filters ...Filter) ([]byte, error) {
	if !isSubscription(subscription) {
		return nil, NotASubscription
	}
	if len(filters) == 0 {
		return nil, NoFilter
	}
	written := appendText([]byte(`["REQ",`), subscription)
	for _, filter := range filters {
		object, err := filter.MarshalJSON()
		if err != nil {
			return nil, err
		}
		written = append(append(written, ','), object...)
	}
	return append(written, ']'), nil
}

// CloseMessage writes a CLOSE (NIP-01), which ends a subscription, as a client sends it. It refuses a subscription
// that's empty or over 64 bytes with NotASubscription.
func CloseMessage(subscription string) ([]byte, error) {
	if !isSubscription(subscription) {
		return nil, NotASubscription
	}
	return append(appendText([]byte(`["CLOSE",`), subscription), ']'), nil
}

// EventMessage writes an EVENT (NIP-01), which publishes event, as a client sends it. It refuses an event no relay
// reads, as ParseEvent refuses one, with ParseEvent's refusals: one that isn't signed, say, whose sig isn't 128
// lowercase hex digits.
func EventMessage(event Event) ([]byte, error) {
	return eventMessage("EVENT", event)
}

// LoginMessage writes an AUTH (NIP-42), which logs the client in with event, a login event (LoginEvent) that its key
// signed, as a client sends it. It refuses as EventMessage does.
func LoginMessage(event Event) ([]byte, error) {
	return eventMessage("AUTH", event)
}

// eventMessage writes a client's message of label that carries event, unless ParseEvent refuses the event.
func eventMessage(label string, event Event) ([]byte, error) {
	object, err := event.MarshalJSON()
	if err != nil {
		return nil, err
	}
	if _, err := ParseEvent(object); err != nil {
		return nil, err
	}
	written := append(appendText([]byte("["), label), ',')
	return append(append(written, object...), ']'), nil
}

// isSubscription reports whether text may be a subscription's ID: from 1 to 64 bytes (NIP-01).
func isSubscription(text string) bool {
	return text != "" && len(text) <= longestSubscription
}

// readText reads raw, a message's value at path, as text into to, and reports whether it was: otherwise it refuses it
// at path.
func readText(raw json.RawMessage, path string, to *string, refusals *strict.Collector) bool {
	err := strict.Decode(raw, to)
	refuseUnder(path, err, refusals)
	return err == nil
}

// refuseUnder records a value's refusals, read from the value alone, at their paths under the value's path in the
// message, as $.kind under $[2] becomes $[2].kind. An error that isn't a strict.Errors, which strict never returns,
// refuses the value as a whole.
func refuseUnder(path string, err error, refusals *strict.Collector) {
	if err == nil {
		return
	}
	var found strict.Errors
	if !errors.As(err, &found) {
		refusals.Refuse(path, strict.ValueRefused)
		return
	}
	for _, refusal := range found {
		refusals.Refuse(path+strings.TrimPrefix(refusal.Path, "$"), refusal.Problem)
	}
}
