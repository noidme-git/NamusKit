package sealed

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"time"

	"github.com/noidme-git/NamusKit/relay/journal"
)

// The index's operations.
const (
	opPut   = "put"
	opHold  = "hold"
	opRead  = "read"
	opShred = "shred"
)

// line is one line of the index. Prev and Hash chain it to the line before: Hash is the SHA-256, as 64 lowercase hex
// digits, of the line's JSON with Hash empty, which holds Prev, the line before's Hash.
type line struct {
	Op     string `json:"op"`
	Ref    Ref    `json:"ref"`
	At     int64  `json:"at"`
	Kind   string `json:"kind,omitempty"`
	Class  Class  `json:"class,omitempty"`
	Until  int64  `json:"until,omitempty"`
	Sum    string `json:"sum,omitempty"`
	By     Actor  `json:"by,omitempty"`
	Reason string `json:"reason,omitempty"`
	Prev   string `json:"prev"`
	Hash   string `json:"hash"`
}

// genesis is the hash a new index's first line follows: 64 zeros.
const genesis = "0000000000000000000000000000000000000000000000000000000000000000"

// hashOf is l's hash: the SHA-256 of its JSON with Hash empty.
func hashOf(l line) (string, error) {
	l.Hash = ""
	data, err := json.Marshal(l)
	if err != nil {
		return "", err
	}
	sum := sha256.Sum256(data)
	return hex.EncodeToString(sum[:]), nil
}

// sumOf is the SHA-256 of an object's sealed bytes, as 64 lowercase hex digits, as its put line holds it.
func sumOf(sealedBytes []byte) string {
	sum := sha256.Sum256(sealedBytes)
	return hex.EncodeToString(sum[:])
}

// appendLine chains l to the index's last line and appends it. The caller holds the lock.
func (s *Store) appendLine(l line) error {
	l.Prev = s.head
	hash, err := hashOf(l)
	if err != nil {
		return err
	}
	l.Hash = hash
	if err := s.index.Append(l); err != nil {
		return err
	}
	s.head = hash
	return nil
}

// replay rebuilds the store's state from its index, and refuses an index with a line that isn't one the store
// writes, or that doesn't follow from those before it (ErrDamaged).
func (s *Store) replay(index *journal.Journal[line]) error {
	number := 1
	s.head = genesis
	err := index.Replay(func(l line) error {
		number++
		hash, err := hashOf(l)
		if err != nil || l.Prev != s.head || l.Hash != hash || !s.apply(l) {
			return fmt.Errorf("sealed: index line %d: %w", number, ErrDamaged)
		}
		s.head = hash
		return nil
	})
	if errors.Is(err, journal.ErrDamaged) {
		return fmt.Errorf("%w: %w", ErrDamaged, err)
	}
	return err
}

// apply brings the index's state up to l, and reports whether l follows from the lines before it.
func (s *Store) apply(l line) bool {
	if !isRef(l.Ref) {
		return false
	}
	o := s.held[l.Ref]
	switch {
	case l.Op == opPut && o == nil && isName(l.Kind, 64) && (l.Class == Online || l.Class == Offline) &&
		isHex64(l.Sum):
		s.held[l.Ref] = &object{kind: l.Kind, class: l.Class, at: time.Unix(l.At, 0).UTC(),
			until: time.Unix(l.Until, 0).UTC(), sum: l.Sum}
	case l.Op == opHold && o != nil && !o.shredded && l.Until > l.At:
		o.hold(time.Unix(l.Until, 0).UTC())
	case l.Op == opRead && o != nil && !o.shredded:
	case l.Op == opShred && o != nil && !o.shredded:
		o.shredded = true
	default:
		return false
	}
	return true
}

// removeStrays removes every file in the store's folders that isn't a live object's, such as one a crash in the
// middle of Put left, and logs how many it removed.
func (s *Store) removeStrays(log func(string)) error {
	removed := 0
	for _, folder := range []string{s.keys, s.objects} {
		entries, err := os.ReadDir(folder)
		if err != nil {
			return err
		}
		before := removed
		for _, entry := range entries {
			if o := s.held[Ref(entry.Name())]; o != nil && !o.shredded {
				continue
			}
			if err := os.RemoveAll(filepath.Join(folder, entry.Name())); err != nil {
				return err
			}
			removed++
		}
		if removed > before {
			if err := syncDir(folder); err != nil {
				return err
			}
		}
	}
	if removed > 0 && log != nil {
		log(fmt.Sprintf("sealed: removed %d files the index doesn't name, which a crash left", removed))
	}
	return nil
}

// isHex64 reports whether text is 64 lowercase hex digits, as a SHA-256 is written.
func isHex64(text string) bool {
	if len(text) != 64 {
		return false
	}
	for _, c := range []byte(text) {
		if (c < '0' || c > '9') && (c < 'a' || c > 'f') {
			return false
		}
	}
	return true
}
