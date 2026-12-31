package nostr

import (
	"strconv"

	"github.com/noidme-git/NamusKit/relay/strict"
)

// Event is a Nostr event (NIP-01): who made it and when, what kind it is, its tags and content, its ID, which is the
// SHA-256 of its serialisation (Serialized), and its author's BIP-340 signature of that ID. Its JSON is NIP-01's, and
// it reads and writes it itself, whichever decoder or encoder asks: UnmarshalJSON reads it as ParseEvent does, and
// MarshalJSON writes it.
type Event struct {
	// ID is the SHA-256 of the event's serialisation, as 64 lowercase hex digits.
	ID string
	// PubKey is the author's public key, the x coordinate BIP-340 signs with, as 64 lowercase hex digits.
	PubKey string
	// CreatedAt is when the author says the event was made, in seconds since 1970 began (UTC).
	CreatedAt int64
	// Kind is what the event is.
	Kind Kind
	// Tags are the event's tags, each its name and then its values. An event ParseEvent reads has them as an empty
	// list, never nil, when it has none.
	Tags [][]string
	// Content is the event's text.
	Content string
	// Sig is the author's BIP-340 signature of the ID, as 128 lowercase hex digits.
	Sig string
}

// IsEventID reports whether text has an event ID's form, as NIP-01 writes it: 64 lowercase hex digits. It checks the
// form alone: Verify checks that an event's ID is its hash.
func IsEventID(text string) bool {
	return isLowercaseHex(text, 64)
}

// IsPublicKey reports whether text has a public key's form, as NIP-01 writes an event's pubkey: 64 lowercase hex
// digits. It checks the form alone, not that the key is a point BIP-340 signs with.
func IsPublicKey(text string) bool {
	return isLowercaseHex(text, 64)
}

// largestExactInteger is 2^53 − 1, the largest integer every JSON reader holds exactly (JavaScript's
// Number.MAX_SAFE_INTEGER): the latest date an event, a since or an until may give, and the largest limit.
const largestExactInteger = 1<<53 - 1

// wireEvent is an event as strict reads it: a key the document leaves out, or gives as null, stays nil.
type wireEvent struct {
	ID        *string     `json:"id"`
	PubKey    *string     `json:"pubkey"`
	CreatedAt *int64      `json:"created_at"`
	Kind      *Kind       `json:"kind"`
	Tags      *[][]string `json:"tags"`
	Content   *string     `json:"content"`
	Sig       *string     `json:"sig"`
}

// ParseEvent reads raw, one JSON object, as an event, strictly: the seven keys NIP-01 names, each exactly as it's
// written, none twice at any depth, and none left out or null; created_at from 0 to 2^53 − 1 and kind from 0 to
// 65,535, as integers with no fraction or exponent; id and pubkey as 64 lowercase hex digits and sig as 128; and tags
// as arrays of strings, each with its name. A refusal is a strict.Errors: strict's own, for a document it refuses, or
// else the values this package refuses, at once, within the bounds a strict.Collector keeps.
//
// It reads the event and nothing more: Verify checks its ID and signature, which costs far more.
func ParseEvent(raw []byte) (Event, error) {
	var wire wireEvent
	if err := strict.Decode(raw, &wire); err != nil {
		return Event{}, err
	}
	var refusals strict.Collector
	if present(&refusals, "$.id", wire.ID != nil) && !IsEventID(*wire.ID) {
		refusals.Refuse("$.id", NotLowercaseHex)
	}
	wire.checkHashed(&refusals)
	if present(&refusals, "$.sig", wire.Sig != nil) && !isLowercaseHex(*wire.Sig, 128) {
		refusals.Refuse("$.sig", NotLowercaseHex)
	}
	if err := refusals.Err(); err != nil {
		return Event{}, err
	}
	event := wire.hashed()
	event.ID, event.Sig = *wire.ID, *wire.Sig
	return event, nil
}

// checkHashed records the refusals of the five fields an event's ID hashes, which an event and a rumor share, in the
// order they're written: pubkey, created_at, kind, tags and content.
func (wire *wireEvent) checkHashed(refusals *strict.Collector) {
	if present(refusals, "$.pubkey", wire.PubKey != nil) && !isLowercaseHex(*wire.PubKey, 64) {
		refusals.Refuse("$.pubkey", NotLowercaseHex)
	}
	if present(refusals, "$.created_at", wire.CreatedAt != nil) && !isDate(*wire.CreatedAt) {
		refusals.Refuse("$.created_at", OutOfRange)
	}
	if present(refusals, "$.kind", wire.Kind != nil) && !wire.Kind.IsValid() {
		refusals.Refuse("$.kind", OutOfRange)
	}
	if present(refusals, "$.tags", wire.Tags != nil) {
		for index, tag := range *wire.Tags {
			if refusals.IsFull() {
				break
			}
			if len(tag) == 0 {
				refusals.Refuse("$.tags["+strconv.Itoa(index)+"]", UnnamedTag)
			}
		}
	}
	present(refusals, "$.content", wire.Content != nil)
}

// hashed is the event of the five fields its ID hashes, once checkHashed has found each of them.
func (wire *wireEvent) hashed() Event {
	return Event{
		PubKey:    *wire.PubKey,
		CreatedAt: *wire.CreatedAt,
		Kind:      *wire.Kind,
		Tags:      *wire.Tags,
		Content:   *wire.Content,
	}
}

// present records NoValue at path for a key an event gives as null or leaves out, and reports whether it's there.
func present(refusals *strict.Collector, path string, isPresent bool) bool {
	if !isPresent {
		refusals.Refuse(path, NoValue)
	}
	return isPresent
}

// UnmarshalJSON reads raw as ParseEvent does, so that no decoder takes an event ParseEvent refuses: encoding/json
// returns ParseEvent's strict.Errors as they are, and strict gives each at its path under the event's, as in
// $.event.kind. It refuses null, as ParseEvent does: a value that may hold no event is a *Event, which both decoders
// leave nil for null.
func (e *Event) UnmarshalJSON(raw []byte) error {
	event, err := ParseEvent(raw)
	if err != nil {
		return err
	}
	*e = event
	return nil
}

// isDate reports whether seconds is a date an event, a since or an until may give: from 1970 to 2^53 − 1 seconds
// after.
func isDate(seconds int64) bool {
	return seconds >= 0 && seconds <= largestExactInteger
}

// isLowercaseHex reports whether text is exactly length lowercase hex digits.
func isLowercaseHex(text string, length int) bool {
	if len(text) != length {
		return false
	}
	for _, c := range []byte(text) {
		if _, isDigit := hexValue(c); !isDigit {
			return false
		}
	}
	return true
}

// parseDecimal reads text as a whole number from 0 to most, written in decimal with no sign and no leading zero, as
// Nostr writes numbers in tags; false for any other text.
func parseDecimal(text string, most int64) (int64, bool) {
	if text == "" || len(text) > 1 && text[0] == '0' {
		return 0, false
	}
	var number int64
	for _, c := range []byte(text) {
		if c < '0' || c > '9' {
			return 0, false
		}
		digit := int64(c - '0')
		if digit > most || number > (most-digit)/10 {
			return 0, false
		}
		number = number*10 + digit
	}
	return number, true
}
