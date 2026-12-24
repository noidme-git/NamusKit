package sealed

import (
	"fmt"
	"os"
	"path/filepath"
	"time"

	"github.com/noidme-git/NamusKit/relay/journal"
)

// The index's operations.
const (
	opPut   = "put"
	opRead  = "read"
	opShred = "shred"
)

// line is one line of the index.
type line struct {
	Op     string `json:"op"`
	Ref    Ref    `json:"ref"`
	At     int64  `json:"at"`
	Kind   string `json:"kind,omitempty"`
	Class  Class  `json:"class,omitempty"`
	Until  int64  `json:"until,omitempty"`
	By     Actor  `json:"by,omitempty"`
	Reason string `json:"reason,omitempty"`
}

// replay rebuilds the store's state from its index, and refuses an index with a line that doesn't follow from those
// before it (ErrDamaged).
func (s *Store) replay(index *journal.Journal[line]) error {
	number := 1
	return index.Replay(func(l line) error {
		number++
		if !s.apply(l) {
			return fmt.Errorf("sealed: index line %d: %w", number, ErrDamaged)
		}
		return nil
	})
}

// apply brings the index's state up to l, and reports whether l follows from the lines before it.
func (s *Store) apply(l line) bool {
	if !isRef(l.Ref) {
		return false
	}
	o := s.held[l.Ref]
	switch {
	case l.Op == opPut && o == nil && isName(l.Kind, 64) && (l.Class == Online || l.Class == Offline):
		s.held[l.Ref] = &object{kind: l.Kind, class: l.Class, at: time.Unix(l.At, 0).UTC(),
			until: time.Unix(l.Until, 0).UTC()}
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
