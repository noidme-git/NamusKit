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

// Op is what an entry of the index records about an object.
type Op string

// The ops.
const (
	// OpPut is the object's put: when, and when its retention ends.
	OpPut Op = "put"
	// OpHold is a legal hold on it: when, until when, by whom and why.
	OpHold Op = "hold"
	// OpRead is a read of it, by Get or Record: when, by whom and why.
	OpRead Op = "read"
	// OpShred is its shredding, by a sweep: when.
	OpShred Op = "shred"
)

// opKey is the op of the line that records which master key the store's data keys are wrapped by: its check, never
// the key.
const opKey Op = "key"

// Entry is one thing the index records about an object.
type Entry struct {
	// Op is what it records.
	Op Op
	// Kind is the object's kind, on its put; empty for the entries after it.
	Kind string
	// At is when, to the second.
	At time.Time
	// Until is when a put's retention or a hold ends; the zero time for a read or a shredding.
	Until time.Time
	// By is who read or held the object; empty for a put or a shredding.
	By Actor
	// Reason is why they read or held it; empty for a put or a shredding.
	Reason string
}

// line is one line of the index. Prev and Hash chain it to the line before: Hash is the SHA-256, as 64 lowercase hex
// digits, of the line's JSON with Hash empty, which holds Prev, the line before's Hash.
type line struct {
	Op     Op     `json:"op"`
	Ref    Ref    `json:"ref,omitempty"`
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

// entry is what l records about its object.
func (l line) entry() Entry {
	e := Entry{Op: l.Op, Kind: l.Kind, At: time.Unix(l.At, 0).UTC(), By: l.By, Reason: l.Reason}
	if l.Until != 0 {
		e.Until = time.Unix(l.Until, 0).UTC()
	}
	return e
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

// walk gives fn each line of the index, in order, once it has checked the line follows the one before it, and
// returns the last line's hash. It refuses an index with a line that isn't one the store writes, or that doesn't
// follow from the lines before it (ErrDamaged), and stops at the first error fn returns, which it returns.
func walk(index *journal.Journal[line], fn func(line) error) (string, error) {
	number, head := 1, genesis
	err := index.Replay(func(l line) error {
		number++
		hash, err := hashOf(l)
		if err != nil || l.Prev != head || l.Hash != hash {
			return fmt.Errorf("sealed: index line %d: %w", number, ErrDamaged)
		}
		if err := fn(l); err != nil {
			return fmt.Errorf("sealed: index line %d: %w", number, err)
		}
		head = hash
		return nil
	})
	if errors.Is(err, journal.ErrDamaged) {
		return "", fmt.Errorf("%w: %w", ErrDamaged, err)
	}
	return head, err
}

// replay rebuilds the store's state from its index.
func (s *Store) replay(index *journal.Journal[line]) error {
	head, err := walk(index, func(l line) error {
		if !s.apply(l) {
			return ErrDamaged
		}
		return nil
	})
	s.head = head
	return err
}

// apply brings the index's state up to l, and reports whether l follows from the lines before it.
func (s *Store) apply(l line) bool {
	if l.Op == opKey {
		if l.Ref != "" || !isHex64(l.Sum) || s.check != "" {
			return false
		}
		s.check = l.Sum
		return true
	}
	if !isRef(l.Ref) {
		return false
	}
	o := s.held[l.Ref]
	isLive := o != nil && !o.shredded
	switch {
	case l.Op == OpPut && o == nil && isName(l.Kind, 64) && (l.Class == Online || l.Class == Offline) &&
		isHex64(l.Sum):
		s.held[l.Ref] = &object{kind: l.Kind, class: l.Class, at: time.Unix(l.At, 0).UTC(),
			until: time.Unix(l.Until, 0).UTC(), sum: l.Sum}
	case l.Op == OpHold && isLive && l.Until > l.At && l.By.isValid() && isReason(l.Reason):
		o.hold(time.Unix(l.Until, 0).UTC())
	case l.Op == OpRead && isLive && l.By.isValid() && isReason(l.Reason):
	case l.Op == OpShred && isLive:
		o.shredded = true
	default:
		return false
	}
	return true
}

// Trail is every entry the index holds about the object ref references, in order, from its put on: a shredded
// object's too, which the index keeps for good. It reads the index afresh, and refuses one that's damaged
// (ErrDamaged), and a reference to no object (ErrNotFound).
func (s *Store) Trail(ref Ref) ([]Entry, error) {
	s.lock.Lock()
	defer s.lock.Unlock()
	if s.index == nil {
		return nil, ErrClosed
	}
	if s.held[ref] == nil {
		return nil, ErrNotFound
	}
	var trail []Entry
	_, err := walk(s.index, func(l line) error {
		if l.Ref == ref {
			trail = append(trail, l.entry())
		}
		return nil
	})
	if err != nil {
		return nil, err
	}
	return trail, nil
}

// removeStrays removes every file in the store's folders that isn't a live object's, such as one a crash in the
// middle of Put left, and logs how many it removed. Open runs it over an index that was there already, or over
// folders that hold only temporary files (checkIndexKept), never over a new index beside objects it doesn't name.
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
