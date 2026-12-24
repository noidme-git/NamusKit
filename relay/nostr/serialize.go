package nostr

import (
	"crypto/sha256"
	"encoding/hex"
	"strconv"
)

// Serialized is the event as NIP-01 hashes it for its ID: [0,pubkey,created_at,kind,tags,content] as JSON with no
// space, its strings written as JavaScript's JSON.stringify writes them, which is how Nostr's clients hash events.
// The seven characters NIP-01 lists are escaped as it says (\n, \", \\, \r, \t, \b and \f), the other control
// characters, which JSON can't hold as they are, as \u00XX in lowercase hex, and every other character as UTF-8, as it
// is: unlike encoding/json, it escapes no <, >, &, U+2028 or U+2029. Nil tags are written as an empty list. Text that
// isn't UTF-8, which ParseEvent never gives, is written byte for byte.
func (e Event) Serialized() []byte {
	serialized := make([]byte, 0, 128+len(e.Content))
	serialized = append(serialized, "[0,"...)
	serialized = appendText(serialized, e.PubKey)
	serialized = append(serialized, ',')
	serialized = strconv.AppendInt(serialized, e.CreatedAt, 10)
	serialized = append(serialized, ',')
	serialized = strconv.AppendInt(serialized, int64(e.Kind), 10)
	serialized = append(serialized, ',')
	serialized = appendTags(serialized, e.Tags)
	serialized = append(serialized, ',')
	serialized = appendText(serialized, e.Content)
	return append(serialized, ']')
}

// MarshalJSON writes the event as NIP-01 sends it: one object with its seven keys in NIP-01's order (id, pubkey,
// created_at, kind, tags, content, sig), with no space, its strings written as Serialized writes them, and nil tags
// as an empty list. ParseEvent reads it back as the event. json.Marshal escapes <, > and &, and U+2028 and U+2029, on
// top of it, unless its Encoder's SetEscapeHTML is false; the JSON reads back as the same event either way.
func (e Event) MarshalJSON() ([]byte, error) {
	written := e.appendUnsigned(make([]byte, 0, 320+len(e.Content)))
	written = append(written, `,"sig":`...)
	written = appendText(written, e.Sig)
	return append(written, '}'), nil
}

// appendUnsigned appends the event's JSON object as MarshalJSON writes it, up to its content and left open: what an
// event and its rumor (MarshalRumor) share.
func (e Event) appendUnsigned(written []byte) []byte {
	written = append(written, `{"id":`...)
	written = appendText(written, e.ID)
	written = append(written, `,"pubkey":`...)
	written = appendText(written, e.PubKey)
	written = append(written, `,"created_at":`...)
	written = strconv.AppendInt(written, e.CreatedAt, 10)
	written = append(written, `,"kind":`...)
	written = strconv.AppendInt(written, int64(e.Kind), 10)
	written = append(written, `,"tags":`...)
	written = appendTags(written, e.Tags)
	written = append(written, `,"content":`...)
	return appendText(written, e.Content)
}

// appendTags appends tags as a JSON list of lists of strings, as Serialized writes them; nil as an empty list.
func appendTags(written []byte, tags [][]string) []byte {
	written = append(written, '[')
	for index, tag := range tags {
		if index > 0 {
			written = append(written, ',')
		}
		written = append(written, '[')
		for position, value := range tag {
			if position > 0 {
				written = append(written, ',')
			}
			written = appendText(written, value)
		}
		written = append(written, ']')
	}
	return append(written, ']')
}

// ComputeID is the ID the event's fields give it: the SHA-256 of Serialized, as 64 lowercase hex digits.
func (e Event) ComputeID() string {
	sum := sha256.Sum256(e.Serialized())
	return hex.EncodeToString(sum[:])
}

// appendText appends text as a JSON string, as Serialized writes it.
func appendText(serialized []byte, text string) []byte {
	const digits = "0123456789abcdef"
	serialized = append(serialized, '"')
	for _, c := range []byte(text) {
		switch c {
		case '\n':
			serialized = append(serialized, `\n`...)
		case '"':
			serialized = append(serialized, `\"`...)
		case '\\':
			serialized = append(serialized, `\\`...)
		case '\r':
			serialized = append(serialized, `\r`...)
		case '\t':
			serialized = append(serialized, `\t`...)
		case '\b':
			serialized = append(serialized, `\b`...)
		case '\f':
			serialized = append(serialized, `\f`...)
		default:
			if c < 0x20 {
				serialized = append(serialized, '\\', 'u', '0', '0', digits[c>>4], digits[c&0xf])
			} else {
				serialized = append(serialized, c)
			}
		}
	}
	return append(serialized, '"')
}
