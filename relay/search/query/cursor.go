package query

import (
	"encoding/base64"
	"encoding/binary"
	"encoding/hex"
	"math"
)

// Cursor is where a page of results ended, so the next page starts just after it: the last result's value in the
// query's sort order (Score, such as its relevance score; the index that made the page gives it its meaning), then its
// published date and its ID, which break ties. A client asks for the next page with after: and the cursor's text, and
// never reads it: the text is opaque to clients, and the client that pages owns only when to ask for more.
//
// A cursor names a position and nothing else, so a forged one is harmless: whatever bytes a client makes, they read
// as a place in the order, which only moves where the page starts. It holds no filter, limit or status, so it can't
// widen what a query finds.
type Cursor struct {
	// Score is the last result's value in the sort order. It's never NaN, which has no place in an order.
	Score float64
	// Published is the last result's published date, in seconds since 1970 began.
	Published int64
	// ID is the last result's event ID, as 64 lowercase hex digits.
	ID string
}

// The cursor's format: a version byte, the score and the date as eight big-endian bytes each, then the ID's 32 bytes.
const (
	cursorVersion = 1
	idSize        = 32
	cursorSize    = 1 + 8 + 8 + idSize
)

// cursorEncoding is base64url without padding, strict, so each cursor has one text: a text with bits set past its last
// byte is refused.
func cursorEncoding() *base64.Encoding {
	return base64.RawURLEncoding.Strict()
}

// Encode gives the cursor's text, for after:: base64url, without padding, of a version byte (1), the score as an IEEE
// 754 double and the published date as a signed integer, both big-endian, and the ID's 32 bytes; 66 characters in
// all. It refuses with ErrCursor a cursor ParseCursor wouldn't read back: an ID that isn't 64 lowercase hex digits,
// or a NaN score.
func (c Cursor) Encode() (string, error) {
	if math.IsNaN(c.Score) || !isLowercaseHex(c.ID, 2*idSize) {
		return "", ErrCursor
	}
	data := make([]byte, 0, cursorSize)
	data = append(data, cursorVersion)
	data = binary.BigEndian.AppendUint64(data, math.Float64bits(c.Score))
	data = binary.BigEndian.AppendUint64(data, uint64(c.Published))
	data, _ = hex.AppendDecode(data, []byte(c.ID))
	return cursorEncoding().EncodeToString(data), nil
}

// ParseCursor reads a cursor's text, as Encode writes it, and refuses any other text with ErrCursor: another length
// or version, padding, characters outside base64url, bits set past the last byte, or a NaN score. Any other bytes
// read as a position, so a forged cursor only moves the page.
func ParseCursor(text string) (Cursor, error) {
	encoding := cursorEncoding()
	if len(text) != encoding.EncodedLen(cursorSize) {
		return Cursor{}, ErrCursor
	}
	data, err := encoding.DecodeString(text)
	if err != nil || len(data) != cursorSize || data[0] != cursorVersion {
		return Cursor{}, ErrCursor
	}
	score := math.Float64frombits(binary.BigEndian.Uint64(data[1:9]))
	if math.IsNaN(score) {
		return Cursor{}, ErrCursor
	}
	return Cursor{
		Score:     score,
		Published: int64(binary.BigEndian.Uint64(data[9:17])),
		ID:        hex.EncodeToString(data[17:]),
	}, nil
}

// isLowercaseHex reports whether text is exactly length lowercase hex digits.
func isLowercaseHex(text string, length int) bool {
	if len(text) != length {
		return false
	}
	for index := range len(text) {
		if c := text[index]; (c < '0' || c > '9') && (c < 'a' || c > 'f') {
			return false
		}
	}
	return true
}
