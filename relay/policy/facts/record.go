package facts

import (
	"errors"
	"fmt"
	"io/fs"
)

// commit records l, unless it holds no part, and puts it in place, as the chain decided, even when the journal can't
// take it: then the store logs it, and records it with the next write. Then it compacts the journal when it's due.
// The caller holds the lock.
func (s *Store) commit(l line) {
	if l == (line{}) {
		return
	}
	if err := s.record(l); err != nil {
		s.logf("facts: a write couldn't be recorded, and will be with the next: %v", describe(err))
	}
	s.state.apply(l)
	s.compactWhenDue()
}

// decide records l, a moderator's decision, and puts it in place once it's recorded: a decision the disk refused
// changes nothing, and its caller makes it again. Then it compacts the journal when it's due. The caller holds the
// lock.
func (s *Store) decide(l line) error {
	if err := s.record(l); err != nil {
		return err
	}
	s.state.apply(l)
	s.compactWhenDue()
	return nil
}

// record writes l at the journal's end. When the journal is behind, a snapshot of every fact replaces it first, so
// no line follows one the journal lacks. A line the journal couldn't take leaves it behind. The caller holds the lock.
func (s *Store) record(l line) error {
	if s.behind {
		if err := s.compact(); err != nil {
			return err
		}
	}
	if err := s.journal.Append(l); err != nil {
		s.behind = true
		return err
	}
	s.lines++
	return nil
}

// compactWhenDue replaces the journal with a snapshot of the facts once it holds the store's bound of lines, and
// twice the lines the snapshot takes, so it grows with the facts, not with the writes. After a compaction fails, the
// journal grows by the bound again before the next try. The caller holds the lock.
func (s *Store) compactWhenDue() {
	if s.behind || s.lines < s.bound || s.lines < 2*s.state.size() || s.lines < s.retryAt {
		return
	}
	if err := s.compact(); err != nil {
		s.retryAt = s.lines + s.bound
		s.logf("facts: the journal couldn't be compacted: %v", describe(err))
	}
}

// compact replaces the journal's lines with a snapshot of the facts, which leaves out the held events that have
// lapsed. The caller holds the lock.
func (s *Store) compact() error {
	s.state.prune(s.now())
	written := 0
	err := s.journal.Compact(func(yield func(line) bool) {
		for l := range s.state.snapshot() {
			written++
			if !yield(l) {
				return
			}
		}
	})
	if err != nil {
		return err
	}
	s.lines, s.behind = written, false
	return nil
}

// logf writes a line to the store's log, when it has one.
func (s *Store) logf(format string, values ...any) {
	if s.log != nil {
		s.log(fmt.Sprintf(format, values...))
	}
}

// describe is err as a log line gives it: for an error opening or writing a file, what was done and what went wrong,
// without the file's path.
func describe(err error) error {
	if failed, isPath := errors.AsType[*fs.PathError](err); isPath {
		return fmt.Errorf("%s: %w", failed.Op, failed.Err)
	}
	return err
}
