package facts

import (
	"fmt"

	"github.com/noidme-git/NamusKit/relay/reload"
)

// commit records l, unless it holds no part, and puts it in place, as the chain decided, even when the journal can't
// take it: then the store logs it, and records it with a later write's snapshot. While the journal is behind after a
// snapshot failed, l waits in memory with the writes before it, and the store tries no snapshot until the backoff
// makes one due. Then it makes room when that's due, and compacts the journal when that's due. The caller holds the
// lock.
func (s *Store) commit(l line) {
	if l.isEmpty() {
		return
	}
	s.backoff.wrote()
	if !s.behind || s.backoff.due() {
		if err := s.record(l); err != nil {
			s.logf("facts: a write couldn't be recorded, and will be with a later one: %v", reload.Describe(err))
		}
	}
	s.state.apply(l)
	s.makeRoomWhenDue()
	s.compactWhenDue()
}

// makeRoomWhenDue makes room once the facts Options.MaxFacts bounds pass the store's mark: MaxFacts, or, after making
// room left more than seven eighths of it, an eighth of MaxFacts more than it left. Making room forgets facts until
// seven eighths of MaxFacts are left (state.makeRoom), so the store makes room once for each eighth of MaxFacts it
// takes in, not at each write. When what it may not forget keeps it past MaxFacts, it logs so, with counts alone. The
// caller holds the lock.
func (s *Store) makeRoomWhenDue() {
	if s.state.bounded() <= s.roomAt {
		return
	}
	slack := max(1, s.maxFacts/8)
	s.state.makeRoom(s.now(), s.maxFacts-slack)
	kept := s.state.bounded()
	if kept > s.maxFacts {
		s.logf("facts: past the bound of %d facts with %d kept, none of which may be forgotten", s.maxFacts, kept)
	}
	s.roomAt = max(s.maxFacts, kept+slack)
}

// decide records l, a moderator's decision, and puts it in place once it's recorded: a decision the disk refused
// changes nothing, and its caller makes it again. A decision doesn't wait for a snapshot's next try: it's rare, and
// it has to be recorded to count. Then it compacts the journal when it's due. The caller holds the lock.
func (s *Store) decide(l line) error {
	s.backoff.wrote()
	if err := s.record(l); err != nil {
		return err
	}
	s.state.apply(l)
	s.compactWhenDue()
	return nil
}

// record writes l at the journal's end. When the journal is behind, a snapshot of every fact replaces it first, so
// no line follows one the journal lacks. A line the journal couldn't take leaves it behind, and resets the backoff,
// whatever wait the compactions that failed before reached: the next write tries a snapshot, and the wait after a try
// that fails starts from one write, since from then on every write is in memory alone until a snapshot works. The
// caller holds the lock.
func (s *Store) record(l line) error {
	if s.behind {
		if err := s.compact(); err != nil {
			return err
		}
	}
	if err := s.journal.Append(l); err != nil {
		s.behind = true
		s.backoff.reset()
		return err
	}
	s.lines++
	return nil
}

// compactWhenDue replaces the journal with a snapshot of the facts once it holds the store's bound of lines, and
// twice the lines the snapshot takes, so it grows with the facts, not with the writes, and once the backoff makes a
// try due. The caller holds the lock.
func (s *Store) compactWhenDue() {
	if s.behind || !s.backoff.due() || s.lines < s.bound || s.lines < 2*s.state.size() {
		return
	}
	if err := s.compact(); err != nil {
		s.logf("facts: the journal couldn't be compacted: %v", reload.Describe(err))
	}
}

// compact replaces the journal's lines with a snapshot of the facts, which leaves out the held events and the tallies
// that have lapsed. A snapshot that fails tells the backoff, which paces the tries; one that works resets it, which
// ends the wait. The caller holds the lock.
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
		s.backoff.failed()
		return err
	}
	s.lines, s.behind = written, false
	s.backoff.reset()
	return nil
}

// backoff paces a store's snapshot tries after one fails. A snapshot costs work and memory in proportion to every
// fact, so after a try fails the next is due one write on, then two writes on, then four, the wait doubling up to the
// bound; a reset ends the wait, so a try is due at once. It counts writes, not time, so the store's clock never
// changes it.
type backoff struct {
	bound  int // the longest wait, in writes
	wait   int // the writes from the last failed try to the next: 1, doubling to bound; 0 if none failed since a reset
	waited int // the writes made since the last failed try
}

// wrote counts a write the store made.
func (b *backoff) wrote() {
	b.waited++
}

// due reports whether a try is due: none failed since the last reset, or the writes made since the last that failed
// make up its wait.
func (b *backoff) due() bool {
	return b.waited >= b.wait
}

// failed records that a try failed: the next is due after twice the last wait, from one write up to the bound. A try
// made before it was due, as a moderator's decision makes one, leaves the pacing as it was: the writes made since the
// last try that was due still bring the next.
func (b *backoff) failed() {
	if !b.due() {
		return
	}
	b.wait, b.waited = min(max(2*b.wait, 1), b.bound), 0
}

// reset ends the wait: a try is due at once, and the wait after the next that fails is one write.
func (b *backoff) reset() {
	b.wait, b.waited = 0, 0
}

// logf writes a line to the store's log, when it has one.
func (s *Store) logf(format string, values ...any) {
	if s.log != nil {
		s.log(fmt.Sprintf(format, values...))
	}
}
