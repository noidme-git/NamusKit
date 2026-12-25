package nostr

import (
	"bytes"
	"encoding/json"
	"strconv"

	"github.com/noidme-git/NamusKit/relay/strict"
)

// The labels of the messages a client sends a relay that ParseClientMessage reads, beside MessageEvent, the label a
// client's EVENT shares with a relay's.
const (
	// MessageRequest is a REQ: the client opens a subscription to the events its filters match.
	MessageRequest MessageType = "REQ"
	// MessageCount is a COUNT (NIP-45): the client asks how many events its filters match, and the relay's answer,
	// which CountResultMessage writes, has the same label.
	MessageCount MessageType = "COUNT"
	// MessageClose is a CLOSE: the client ends a subscription.
	MessageClose MessageType = "CLOSE"
)

// ClientMessage is a message a client sends a relay (NIP-01, NIP-45), as ParseClientMessage reads it.
type ClientMessage struct {
	// Type is the message's label. ParseClientMessage reads the rest of a REQ, a COUNT, a CLOSE and an EVENT, and
	// gives a message of any other label, such as an AUTH, by its label alone.
	Type MessageType
	// Subscription is the ID of the subscription a REQ opens or a CLOSE ends, or of the query a COUNT asks, which
	// the relay's answer names.
	Subscription string
	// Filters are a REQ's or a COUNT's filters, each read as ParseFilter reads one: at least one.
	Filters []Filter
	// Event is an EVENT's event, read as ParseEvent reads one, and not verified.
	Event Event
}

// ParseClientMessage reads raw, one JSON array, as a message a client sends, strictly: a label, then for a REQ or a
// COUNT a subscription and one filter or more, for a CLOSE a subscription, and for an EVENT an event, and nothing
// more. A subscription is text of 1 to 64 bytes; a filter is read as ParseFilter reads one, and an event as
// ParseEvent reads one. A message of another label is read as far as its label, and given by it alone.
//
// A refusal is a strict.Errors: strict's own, NotAMessage for an array with no label or another count of values than
// its label takes, NotASubscription, NoFilter for a REQ or a COUNT with none, or ParseFilter's or ParseEvent's
// refusals at their paths under the value's, as in $[2].kinds[0]. With a refusal, it still gives what it read before
// the fault: the message's label, once read, and the subscription of a REQ, a COUNT or a CLOSE, once read as one; so
// a relay answers a request it refuses with a CLOSED that names the subscription. Never its filters or its event.
func ParseClientMessage(raw []byte) (ClientMessage, error) {
	var values []json.RawMessage
	if err := strict.Decode(raw, &values); err != nil {
		return ClientMessage{}, err
	}
	var refusals strict.Collector
	if len(values) == 0 {
		refusals.Refuse("$", NotAMessage)
		return ClientMessage{}, refusals.Err()
	}
	var label string
	if !readText(values[0], "$[0]", &label, &refusals) {
		return ClientMessage{}, refusals.Err()
	}
	message := ClientMessage{Type: MessageType(label)}
	switch message.Type {
	case MessageRequest, MessageCount:
		return readRequest(values, message, &refusals)
	case MessageClose:
		if len(values) != 2 {
			refusals.Refuse("$", NotAMessage)
			return message, refusals.Err()
		}
		readSubscription(values[1], &message, &refusals)
		return message, refusals.Err()
	case MessageEvent:
		if len(values) != 2 {
			refusals.Refuse("$", NotAMessage)
			return message, refusals.Err()
		}
		event, err := ParseEvent(values[1])
		if err != nil {
			refuseUnder("$[1]", err, &refusals)
			return message, refusals.Err()
		}
		message.Event = event
		return message, nil
	}
	return message, nil
}

// readRequest reads the rest of a REQ or a COUNT, message holding its label: its subscription, then its filters.
func readRequest(values []json.RawMessage, message ClientMessage, refusals *strict.Collector) (ClientMessage, error) {
	if len(values) < 2 {
		refusals.Refuse("$", NotAMessage)
		return message, refusals.Err()
	}
	if !readSubscription(values[1], &message, refusals) {
		return message, refusals.Err()
	}
	if len(values) == 2 {
		refusals.Refuse("$", NoFilter)
		return message, refusals.Err()
	}
	filters := make([]Filter, 0, len(values)-2)
	for index, value := range values[2:] {
		if refusals.IsFull() {
			break
		}
		filter, err := ParseFilter(value)
		refuseUnder(itemPath(index+2), err, refusals)
		filters = append(filters, filter)
	}
	if err := refusals.Err(); err != nil {
		return message, err
	}
	message.Filters = filters
	return message, nil
}

// readSubscription reads a message's second value as its subscription into message, and reports whether it was one:
// otherwise it refuses it at $[1].
func readSubscription(raw json.RawMessage, message *ClientMessage, refusals *strict.Collector) bool {
	var subscription string
	if !readText(raw, "$[1]", &subscription, refusals) {
		return false
	}
	if !isSubscription(subscription) {
		refusals.Refuse("$[1]", NotASubscription)
		return false
	}
	message.Subscription = subscription
	return true
}

// itemPath is the JSON path of a message's value at index.
func itemPath(index int) string {
	return "$[" + strconv.Itoa(index) + "]"
}

// StoredEventMessage writes an EVENT a relay sends a subscription (NIP-01): the subscription's ID, then stored, the
// event's JSON as the relay stored it, byte for byte. It's never written again, so a client reads the bytes its
// author's client sent. The relay read stored as an event when it stored it, as ParseEvent reads one; this checks
// only that it's one JSON object, so a message never carries more than its event. It refuses a subscription that
// isn't from 1 to 64 bytes with NotASubscription, stored that isn't one JSON value with strict.Syntax, and one that
// isn't an object with strict.WrongType.
func StoredEventMessage(subscription string, stored []byte) ([]byte, error) {
	if !isSubscription(subscription) {
		return nil, NotASubscription
	}
	if !json.Valid(stored) {
		return nil, strict.Syntax
	}
	if bytes.TrimLeft(stored, " \t\r\n")[0] != '{' {
		return nil, strict.WrongType
	}
	written := make([]byte, 0, len(`["EVENT","",]`)+2*len(subscription)+len(stored))
	written = append(appendText(append(written, `["EVENT",`...), subscription), ',')
	return append(append(written, stored...), ']'), nil
}

// EndOfStoredMessage writes an EOSE (NIP-01): the subscription's stored events have all been sent. It refuses a
// subscription that isn't from 1 to 64 bytes with NotASubscription.
func EndOfStoredMessage(subscription string) ([]byte, error) {
	if !isSubscription(subscription) {
		return nil, NotASubscription
	}
	return append(appendText([]byte(`["EOSE",`), subscription), ']'), nil
}

// ClosedMessage writes a CLOSED (NIP-01): the relay ended the subscription, or refused it, for reason. It refuses a
// subscription that isn't from 1 to 64 bytes with NotASubscription, and a reason Validate refuses with NotAReason.
func ClosedMessage(subscription string, reason Reason) ([]byte, error) {
	if !isSubscription(subscription) {
		return nil, NotASubscription
	}
	if err := reason.Validate(); err != nil {
		return nil, err
	}
	written := append(appendText([]byte(`["CLOSED",`), subscription), ',')
	return append(appendText(written, reason.String()), ']'), nil
}

// NoticeMessage writes a NOTICE (NIP-01), about no subscription, such as a message the relay can't read. Its words
// are reason's text, so a client reads its code and rule as it reads a CLOSED's. It refuses a reason Validate
// refuses with NotAReason.
func NoticeMessage(reason Reason) ([]byte, error) {
	if err := reason.Validate(); err != nil {
		return nil, err
	}
	return append(appendText([]byte(`["NOTICE",`), reason.String()), ']'), nil
}

// OKMessage writes an OK (NIP-01), the relay's answer to the event whose ID is eventID: accepted, or refused for
// reason. A refusal gives a reason, as NIP-01 asks; an acceptance gives one or the zero Reason, written as empty
// text. It refuses an ID that isn't 64 lowercase hex digits with NotLowercaseHex, and a reason Validate refuses with
// NotAReason.
func OKMessage(eventID string, accepted bool, reason Reason) ([]byte, error) {
	if !isLowercaseHex(eventID, 64) {
		return nil, NotLowercaseHex
	}
	text := ""
	if !accepted || reason != (Reason{}) {
		if err := reason.Validate(); err != nil {
			return nil, err
		}
		text = reason.String()
	}
	written := append(strconv.AppendBool(append(appendText([]byte(`["OK",`), eventID), ','), accepted), ',')
	return append(appendText(written, text), ']'), nil
}

// CountResultMessage writes a relay's COUNT (NIP-45): how many events the filters of the query named subscription
// match, as {"count":n}. It refuses a subscription that isn't from 1 to 64 bytes with NotASubscription, and a count
// below 0, or above 2^53 − 1, the largest integer every JSON reader holds exactly, with OutOfRange.
func CountResultMessage(subscription string, count int) ([]byte, error) {
	if !isSubscription(subscription) {
		return nil, NotASubscription
	}
	if count < 0 || int64(count) > largestExactInteger {
		return nil, OutOfRange
	}
	written := append(appendText([]byte(`["COUNT",`), subscription), `,{"count":`...)
	return append(strconv.AppendInt(written, int64(count), 10), "}]"...), nil
}
