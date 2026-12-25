package casejournal

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"time"
)

// line is one line of the journal, its keys in the order the package's documentation gives.
type line struct {
	Seq   uint64          `json:"seq"`
	Prev  string          `json:"prev"`
	At    int64           `json:"at"`
	Actor Actor           `json:"actor"`
	Op    string          `json:"op"`
	Case  string          `json:"case,omitempty"`
	Data  json.RawMessage `json:"data,omitempty"`
	Hash  string          `json:"hash,omitempty"`
}

// The ops a line may hold.
const (
	opOpen     = "open"
	opMove     = "move"
	opTrace    = "trace"
	opShred    = "shred"
	opRefer    = "refer"
	opEvidence = "evidence"
	opSnapshot = "snapshot"
)

// genesis is the hash a journal's first line follows: 64 zeros.
const genesis = "0000000000000000000000000000000000000000000000000000000000000000"

// canonical is l's canonical form: l as the store writes it, without its hash. It fails only for data that isn't
// JSON, which no line read strictly or made by the store holds.
func (l line) canonical() ([]byte, error) {
	l.Hash = ""
	return encode(l)
}

// hashOf is the hash of l's canonical form, as 64 lowercase hex digits.
func (l line) hashOf() (string, error) {
	canonical, err := l.canonical()
	if err != nil {
		return "", err
	}
	sum := sha256.Sum256(canonical)
	return hex.EncodeToString(sum[:]), nil
}

// time is when l was written, in UTC.
func (l line) time() time.Time {
	return time.Unix(l.At, 0).UTC()
}

// point is where l stands in the chain.
func (l line) point() Point {
	return Point{Seq: l.Seq, At: l.time(), Hash: l.Hash}
}

// isShaped reports whether l has the values every line has, each as the store writes them: a number, a prev and a
// hash, a time it may hold, an op, and an actor, the journal's own for a checkpoint or a snapshot and for no other op.
func (l line) isShaped() bool {
	isJournals := l.Op == opCheckpoint || l.Op == opSnapshot
	return l.Seq > 0 && isHash(l.Prev) && isHash(l.Hash) && isTime(l.At) && l.Actor.isValid() && l.Op != "" &&
		(l.Actor == journalActor) == isJournals
}

// encode is v as encoding/json writes it, its text as it is, with none of the escapes for HTML, and no newline.
func encode(v any) ([]byte, error) {
	var out bytes.Buffer
	encoder := json.NewEncoder(&out)
	encoder.SetEscapeHTML(false)
	if err := encoder.Encode(v); err != nil {
		return nil, err
	}
	return bytes.TrimSuffix(out.Bytes(), []byte("\n")), nil
}

// largestTime is 2^53 − 1, the largest number of seconds every JSON reader holds exactly.
const largestTime = 1<<53 - 1

// isTime reports whether seconds is a time a line holds: from 1970 to 2^53 − 1 seconds after.
func isTime(seconds int64) bool {
	return seconds >= 0 && seconds <= largestTime
}

// isHash reports whether text is a SHA-256 as 64 lowercase hex digits.
func isHash(text string) bool {
	return isLowercaseHex(text, 64)
}

// isLowercaseHex reports whether text is exactly length lowercase hex digits.
func isLowercaseHex(text string, length int) bool {
	if len(text) != length {
		return false
	}
	for _, c := range []byte(text) {
		if (c < '0' || c > '9') && (c < 'a' || c > 'f') {
			return false
		}
	}
	return true
}
