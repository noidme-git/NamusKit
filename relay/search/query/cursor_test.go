package query_test

import (
	"encoding/base64"
	"encoding/binary"
	"errors"
	"math"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/search/query"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// sampleID is an event ID, as 64 lowercase hex digits.
const sampleID = "abababababababababababababababababababababababababababababababab"

// A cursor reads back as the cursor it was written from, whatever position it names.
func TestCursorRoundTrip(t *testing.T) {
	tests := []struct {
		name   string
		cursor query.Cursor
	}{
		{"the first position", query.Cursor{ID: strings.Repeat("0", 64)}},
		{"a score with a fraction", query.Cursor{Score: 12.5, Published: 1_735_000_000, ID: sampleID}},
		{"a score below zero", query.Cursor{Score: -3.25, Published: 7, ID: sampleID}},
		{"the latest date a filter takes", query.Cursor{Score: 1, Published: 1<<53 - 1, ID: sampleID}},
		{"the smallest score above zero", query.Cursor{Score: math.SmallestNonzeroFloat64, ID: sampleID}},
		{"a score past every other", query.Cursor{Score: math.Inf(1), Published: 1, ID: strings.Repeat("f", 64)}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			text, err := test.cursor.Encode()
			if err != nil {
				t.Fatalf("Encode: %v", err)
			}
			if len(text) != 66 || strings.Trim(text, base64URLAlphabet) != "" {
				t.Errorf("Encode gave %q: want 66 characters of base64url, without padding", text)
			}
			testkit.CheckSeeds(t, "FuzzParseCursor", []byte(text))
			got, err := query.ParseCursor(text)
			if err != nil {
				t.Fatalf("ParseCursor(%q): %v", text, err)
			}
			if got != test.cursor {
				t.Errorf("ParseCursor(%q) = %+v, want %+v", text, got, test.cursor)
			}
		})
	}
}

// base64URLAlphabet is base64url's alphabet (RFC 4648 §5).
const base64URLAlphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"

// A cursor's text is the one format a relay reads back after a restart: a version byte (1), the score as an IEEE 754
// double and the published date as a signed integer, both big-endian, then the ID's 32 bytes, in base64url without
// padding. The tokens are an independent encoder's (Python's struct and base64).
func TestCursorFormat(t *testing.T) {
	tests := []struct {
		cursor query.Cursor
		want   string
	}{
		{query.Cursor{Score: 1, Published: 2, ID: strings.Repeat("0", 63) + "1"},
			"AT_wAAAAAAAAAAAAAAAAAAIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQ"},
		{query.Cursor{Score: 12.5, Published: 1_735_000_000, ID: sampleID},
			"AUApAAAAAAAAAAAAAGdp_8Crq6urq6urq6urq6urq6urq6urq6urq6urq6urq6urqw"},
	}
	for _, test := range tests {
		testkit.CheckSeeds(t, "FuzzParseCursor", []byte(test.want))
		got, err := test.cursor.Encode()
		if err != nil || got != test.want {
			t.Errorf("Encode(%+v) = %q, %v; want %q", test.cursor, got, err, test.want)
		}
	}
}

// A token that isn't a cursor's text is refused: one of another length or version, padded, in standard base64, with
// bits set past the last byte (so each cursor has one text), or with a score that has no place in an order.
func TestParseCursorRefuses(t *testing.T) {
	good := "AT_wAAAAAAAAAAAAAAAAAAIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQ"
	tests := []struct {
		name string
		text string
	}{
		{"nothing", ""},
		{"one character short", good[:65]},
		{"one character more", good + "A"},
		{"padded", good + "=="},
		{"standard base64's characters", strings.Replace(good, "_", "/", 1)},
		{"bits past the last byte", good[:65] + "R"},
		{"version 0", token(0, 1, 2, sampleID)},
		{"version 2", token(2, 1, 2, sampleID)},
		{"a score that is not a number", token(1, math.NaN(), 2, sampleID)},
		{"spaces", " " + good[1:]},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParseCursor", []byte(test.text))
			if got, err := query.ParseCursor(test.text); !errors.Is(err, query.ErrCursor) {
				t.Errorf("ParseCursor(%q) = %+v, %v; want ErrCursor", test.text, got, err)
			}
		})
	}
}

// A cursor carries a position and nothing else, so a client may forge one: whatever bytes it makes, the cursor names
// a place in the order, and the relay reads it as that place, never as more.
func TestAForgedCursorIsOnlyAPosition(t *testing.T) {
	forged := token(1, -1e300, -5, strings.Repeat("f", 64))
	testkit.CheckSeeds(t, "FuzzParseCursor", []byte(forged))
	got, err := query.ParseCursor(forged)
	if err != nil {
		t.Fatalf("ParseCursor of a forged cursor: %v", err)
	}
	want := query.Cursor{Score: -1e300, Published: -5, ID: strings.Repeat("f", 64)}
	if got != want {
		t.Errorf("ParseCursor of a forged cursor = %+v, want %+v", got, want)
	}
}

// Encode writes only a cursor ParseCursor reads back.
func TestEncodeRefuses(t *testing.T) {
	tests := []struct {
		name   string
		cursor query.Cursor
	}{
		{"no ID", query.Cursor{Score: 1}},
		{"an ID in upper case", query.Cursor{ID: strings.ToUpper(sampleID)}},
		{"an ID one digit short", query.Cursor{ID: sampleID[:63]}},
		{"an ID that isn't hex", query.Cursor{ID: strings.Repeat("g", 64)}},
		{"a score that is not a number", query.Cursor{Score: math.NaN(), ID: sampleID}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got, err := test.cursor.Encode(); !errors.Is(err, query.ErrCursor) {
				t.Errorf("Encode = %q, %v; want ErrCursor", got, err)
			}
		})
	}
}

// token writes a cursor's text by hand, as a client forging one would: a version, a score, a date and an ID.
func token(version byte, score float64, published int64, id string) string {
	data := []byte{version}
	data = binary.BigEndian.AppendUint64(data, math.Float64bits(score))
	data = binary.BigEndian.AppendUint64(data, uint64(published))
	for index := 0; index < len(id); index += 2 {
		high, low := strings.IndexByte(hexDigits, id[index]), strings.IndexByte(hexDigits, id[index+1])
		data = append(data, byte(high<<4|low))
	}
	return base64.RawURLEncoding.EncodeToString(data)
}

// hexDigits are the lowercase hex digits, by value.
const hexDigits = "0123456789abcdef"
