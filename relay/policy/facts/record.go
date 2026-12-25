package facts

import (
	"errors"
	"fmt"
	"io/fs"
	"os"
)

// commit records l, unless it holds no part, and puts it in place, as the chain decided, even when the journal can't
// take it: then the store logs it, and records it with a later write's snapshot. While the journal is behind after a
// snapshot failed, l waits in memory with the writes before it, and the store tries no snapshot until it's due. Then
// it compacts the journal when that's due. The caller holds the lock.
func (s *Store) commit(l line) {
	if l.isEmpty() {
		return
	}
	s.writes++
	if !s.behind || s.writes >= s.retryAt {
		if err := s.record(l); err != nil {
			s.logf("facts: a write couldn't be recorded, and will be with a later one: %v", describe(err))
		}
	}
	s.state.apply(l)
	s.compactWhenDue()
}

// decide records l, a moderator's decision, and puts it in place once it's recorded: a decision the disk refused
// changes nothing, and its caller makes it again. A decision doesn't wait for a snapshot's next try: it's rare, and
// it has to be recorded to count. Then it compacts the journal when it's due. The caller holds the lock.
func (s *Store) decide(l line) error {
	s.writes++
	if err := s.record(l); err != nil {
		return err
	}
	s.state.apply(l)
	s.compactWhenDue()
	return nil
}

// record writes l at the journal's end. When the journal is behind, a snapshot of every fact replaces it first, so
// no line follows one the journal lacks. A line the journal couldn't take leaves it behind, and starts the snapshot
// tries again, whatever wait the compactions that failed before reached: the next write tries one, and the wait after
// a try that fails starts from one write, since from then on every write is in memory alone until a snapshot works.
// The caller holds the lock.
func (s *Store) record(l line) error {
	if s.behind {
		if err := s.compact(); err != nil {
			return err
		}
	}
	if err := s.journal.Append(l); err != nil {
		s.behind, s.retryAt, s.wait = true, 0, 0
		return err
	}
	s.lines++
	return nil
}

// compactWhenDue replaces the journal with a snapshot of the facts once it holds the store's bound of lines, and
// twice the lines the snapshot takes, so it grows with the facts, not with the writes. The caller holds the lock.
func (s *Store) compactWhenDue() {
	if s.behind || s.writes < s.retryAt || s.lines < s.bound || s.lines < 2*s.state.size() {
		return
	}
	if err := s.compact(); err != nil {
		s.logf("facts: the journal couldn't be compacted: %v", describe(err))
	}
}

// compact replaces the journal's lines with a snapshot of the facts, which leaves out the held events that have
// lapsed. A snapshot costs work and memory in proportion to every fact, so after one fails, the store tries the next
// at the next write, then two writes on, then four, the wait doubling up to its bound, but for a moderator's
// decision, which tries at once; a snapshot that works ends the wait. The caller holds the lock.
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
		s.wait = min(max(2*s.wait, 1), s.bound)
		s.retryAt = s.writes + s.wait
		return err
	}
	s.lines, s.behind, s.retryAt, s.wait = written, false, 0, 0
	return nil
}

// logf writes a line to the store's log, when it has one.
func (s *Store) logf(format string, values ...any) {
	if s.log != nil {
		s.log(fmt.Sprintf(format, values...))
	}
}

// describe is err as a log line gives it: for an error opening, writing or renaming a file, what was done and what
// went wrong, without the files' paths.
func describe(err error) error {
	if failed, isPath := errors.AsType[*fs.PathError](err); isPath {
		return fmt.Errorf("%s: %w", failed.Op, failed.Err)
	}
	if failed, isLink := errors.AsType[*os.LinkError](err); isLink {
		return fmt.Errorf("%s: %w", failed.Op, failed.Err)
	}
	return err
}
