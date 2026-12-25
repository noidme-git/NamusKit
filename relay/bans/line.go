package bans

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"time"

	"github.com/noidme-git/NamusKit/relay/strict"
)

// line is one line of a ban file, as JSON, its keys in the order the package's documentation gives.
type line struct {
	V      int     `json:"v"`
	Type   Subject `json:"type"`
	Value  string  `json:"value"`
	Lift   bool    `json:"lift,omitempty"`
	Why    string  `json:"why"`
	Ticket string  `json:"ticket"`
	At     int64   `json:"at"`
	Until  int64   `json:"until,omitempty"`
	Prev   string  `json:"prev"`
	Hash   string  `json:"hash,omitempty"`
}

// version is the format's version, which every line gives as "v".
const version = 1

// genesis is the hash a new list's first line follows: 64 zeros.
const genesis = "0000000000000000000000000000000000000000000000000000000000000000"

// hashKey is what comes before a line's hash, and hashEnd what comes after it.
const (
	hashKey = `,"hash":"`
	hashEnd = `"}`
)

// opening is how every line encodeLine writes starts: the version, 1, and the key of the subject.
const opening = `{"v":1,"type":"`

// isTorn reports whether text, a last line with no newline, is torn: the start of a line, as a writer stopped in the
// middle of its write leaves, rather than a whole line, which ends with its hash, or something else.
func isTorn(text []byte) bool {
	if _, _, whole := splitHash(text); whole {
		return false
	}
	start := min(len(text), len(opening))
	return string(text[:start]) == opening[:start]
}

// encodeLine is e's line following prev, ended by a newline, and its hash.
func encodeLine(prev string, e Entry) ([]byte, string, error) {
	w := line{V: version, Type: e.Subject, Value: e.Value, Lift: e.Lift, Why: e.Why, Ticket: e.Ticket,
		At: e.At.Unix(), Prev: prev}
	if !e.Until.IsZero() {
		w.Until = e.Until.Unix()
	}
	var text bytes.Buffer
	encoder := json.NewEncoder(&text)
	encoder.SetEscapeHTML(false)
	if err := encoder.Encode(w); err != nil {
		return nil, "", err
	}
	covered := bytes.TrimSuffix(text.Bytes(), []byte("}\n"))
	hash := hashOf(covered)
	encoded := append(covered, hashKey+hash+hashEnd+"\n"...)
	return encoded, hash, nil
}

// decodeLine reads one line, without its newline: its entry, the hash it follows and its own, and its fault, or ""
// for none. A line with a fault gives no entry, but gives its hash when its end holds one, so the next line can be
// checked against it.
func decodeLine(text []byte) (e Entry, prev, hash string, fault Fault) {
	hash, covered, found := splitHash(text)
	if !found {
		return Entry{}, "", "", Unreadable
	}
	var w line
	if strict.Decode(text, &w) != nil || w.V != version || !isLowercaseHex64(w.Prev) || w.Hash != hash {
		return Entry{}, "", hash, Unreadable
	}
	e = Entry{Subject: w.Type, Value: w.Value, Lift: w.Lift, Why: w.Why, Ticket: w.Ticket,
		At: time.Unix(w.At, 0).UTC()}
	if w.Until != 0 {
		e.Until = time.Unix(w.Until, 0).UTC()
	}
	if e.check() != nil {
		return Entry{}, "", hash, Unreadable
	}
	if hashOf(covered) != hash {
		return Entry{}, "", hash, Edited
	}
	return e, w.Prev, hash, ""
}

// splitHash finds the hash at a line's end: the line ends with hashKey, 64 lowercase hex digits and hashEnd. It
// returns the digits and what comes before hashKey, which they cover.
func splitHash(text []byte) (hash string, covered []byte, found bool) {
	tail := len(hashKey) + 64 + len(hashEnd)
	if len(text) <= tail || !bytes.HasSuffix(text, []byte(hashEnd)) {
		return "", nil, false
	}
	at := len(text) - tail
	digits := string(text[at+len(hashKey) : len(text)-len(hashEnd)])
	if string(text[at:at+len(hashKey)]) != hashKey || !isLowercaseHex64(digits) {
		return "", nil, false
	}
	return digits, text[:at], true
}

// hashOf is the SHA-256 of data, as 64 lowercase hex digits.
func hashOf(data []byte) string {
	sum := sha256.Sum256(data)
	return hex.EncodeToString(sum[:])
}
