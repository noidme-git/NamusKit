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
	serialized = append(serialized, ",["...)
	for index, tag := range e.Tags {
		if index > 0 {
			serialized = append(serialized, ',')
		}
		serialized = append(serialized, '[')
		for position, value := range tag {
			if position > 0 {
				serialized = append(serialized, ',')
			}
			serialized = appendText(serialized, value)
		}
		serialized = append(serialized, ']')
	}
	serialized = append(serialized, "],"...)
	serialized = appendText(serialized, e.Content)
	return append(serialized, ']')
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
