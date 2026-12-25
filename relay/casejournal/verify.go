package casejournal

import (
	"errors"
	"strconv"
	"strings"
	"time"

	"github.com/noidme-git/NamusKit/relay/journal"
)

// Report says how much of a journal checks, from its first line. Of a journal whose lines check but that doesn't end
// with the store's last line, the store can't tell the lines after its last checkpoint from others', so Verify
// reports it only up to that checkpoint.
type Report struct {
	// Lines is how many lines check, from the first.
	Lines int
	// Last is the last line that checks; the zero Point when none does.
	Last Point
	// Checkpoint is the last checkpoint that checks, which vouches for every line up to it; the zero Point when none
	// does.
	Checkpoint Point
}

// Point is where a line stands in the chain.
type Point struct {
	// Seq is the line's number in the chain.
	Seq uint64
	// At is when the line was written.
	At time.Time
	// Hash is the line's hash, as 64 lowercase hex digits.
	Hash string
}

// Break is where a journal stops checking: the line, by its number in the file, the header line 1, and what's wrong
// with it, which errors.Is matches. It never holds the line's text.
type Break struct {
	// Line is the line's number in the file, counted from 1 for the header.
	Line int
	// Problem is what's wrong with the line: ErrDamaged, ErrEdited, ErrUnlinked, ErrSignature or ErrShort.
	Problem Error
}

// Error renders the break with the line's number, never its text.
func (b *Break) Error() string {
	return "casejournal: line " + strconv.Itoa(b.Line) + ": " + strings.TrimPrefix(string(b.Problem), "casejournal: ")
}

// Unwrap is the break's problem, so errors.Is matches it.
func (b *Break) Unwrap() error {
	return b.Problem
}

// Verify checks the journal's file as Open does, while the store runs, as far as the store has written it, and that
// it ends there with the last line the store wrote. It gives how much of it checks, and a *Break where it stops
// checking, or the error reading the file. A file whose lines check but that doesn't end with the store's last line,
// as when lines were removed from its end, or changed after its last checkpoint and hashed and chained again, checks
// up to that checkpoint, and breaks with ErrShort at the line after it. Lines another writer adds after the store's
// last line lie past what it has written, so Verify finds them only once the store appends a line after them, and
// breaks then, as Open does; until then it reports the lines the store wrote.
func (s *Store) Verify() (Report, error) {
	s.lock.RLock()
	defer s.lock.RUnlock()
	walk, err := s.walkWritten()
	if errors.Is(err, ErrShort) {
		return walk.vouched, err
	}
	return walk.report, err
}

// walkWritten walks the journal in place, checks that it ends with the last line the store wrote, and gives the walk.
// It returns a *Break where a line stops checking; ErrShort's, at the line after the last checkpoint, for a journal
// that doesn't end with that line, cut short or not; or the error reading it. The caller holds the lock, to read or
// to write.
func (s *Store) walkWritten() (*walker, error) {
	walk := newWalker(s.keys)
	if err := walk.replay(s.journal); err != nil {
		return walk, err
	}
	if !s.isWrittenBy(walk) {
		return walk, walk.unvouched()
	}
	return walk, nil
}

// isWrittenBy reports whether the journal walked ends with the last line the store wrote: its head, or, after a
// compaction that failed, while the store can't tell which journal is in place, the compaction's closing checkpoint.
// The caller holds the lock, to read or to write.
func (s *Store) isWrittenBy(walk *walker) bool {
	return walk.endsWith(s.head) || s.unsettled != nil && walk.endsWith(s.unsettled.point())
}

// walker checks a journal's lines in order, and builds the index they make.
type walker struct {
	keys        keyring
	index       *index
	report      Report
	line        int    // the number in the file of the last line read, the header line 1
	first       Point  // the first line that checks
	checkpoint  line   // the last checkpoint that checks
	vouched     Report // the report at the last checkpoint that checks, which vouches for the lines up to it
	vouchedLine int    // the number in the file of that checkpoint, the header's 1 when none checks
	snapshotted bool   // the walk is in a compacted journal's snapshot, between its first checkpoint and its second
	audited     bool   // the walk has passed a checkpoint the audit key signed, after which no retired key's checks
}

// newWalker is a walker at a journal's start, checking checkpoints against keys.
func newWalker(keys keyring) *walker {
	return &walker{keys: keys, index: newIndex(), line: 1, vouchedLine: 1}
}

// replay walks every line of j, and returns a *Break at the first that doesn't check; for a file shorter than what
// the store wrote, after walking the lines it still holds, ErrShort's at the line after its last checkpoint; or the
// error reading it.
func (w *walker) replay(j *journal.Journal[line]) error {
	err := j.Replay(func(l line) error {
		w.line++
		return w.step(l)
	})
	switch {
	case errors.Is(err, journal.ErrShort):
		return w.unvouched()
	case errors.Is(err, journal.ErrDamaged):
		return &Break{Line: w.line + 1, Problem: ErrDamaged}
	}
	return err
}

// ended is the break of a journal walked to its end that ends where none may: in a compacted journal's snapshot,
// before the checkpoint that signs it, ErrShort at the line after its last; nil for one that ends where a journal may.
func (w *walker) ended() error {
	if w.snapshotted {
		return &Break{Line: w.line + 1, Problem: ErrShort}
	}
	return nil
}

// step checks l, the line after the last, and applies it to the index; it returns a *Break when l doesn't check.
func (w *walker) step(l line) error {
	if !l.isShaped() {
		return w.broken(ErrDamaged)
	}
	hash, err := l.hashOf()
	switch {
	case err != nil:
		return w.broken(ErrDamaged)
	case hash != l.Hash:
		return w.broken(ErrEdited)
	case !w.follows(l):
		return w.broken(ErrUnlinked)
	}
	switch {
	case l.Op == opCheckpoint:
		key, signed := w.keys.signedBy(l)
		if !signed || w.audited && key != w.keys.audit {
			return w.broken(ErrSignature)
		}
		w.audited = w.audited || key == w.keys.audit
		w.snapshotted = w.report.Lines == 0
		w.checkpoint, w.report.Checkpoint = l, l.point()
	case w.snapshotted != (l.Op == opSnapshot):
		// A compacted journal's snapshot holds snapshots alone, and none is anywhere else: an op there is a journal
		// cut short at a checkpoint.
		if w.snapshotted {
			return w.broken(ErrUnlinked)
		}
		return w.broken(ErrDamaged)
	default:
		file, err := w.index.next(l)
		if err != nil {
			return w.broken(ErrDamaged)
		}
		w.index.put(file)
	}
	if w.report.Lines == 0 {
		w.first = l.point()
	}
	w.report.Last = l.point()
	w.report.Lines++
	if l.Op == opCheckpoint {
		w.vouched, w.vouchedLine = w.report, w.line
	}
	return nil
}

// endsWith reports whether the journal walked ends with the line at: the zero Point for a journal of no lines.
func (w *walker) endsWith(at Point) bool {
	return w.report.Last.Seq == at.Seq && w.report.Last.Hash == at.Hash
}

// unvouched is the break of a journal walked that doesn't end with the line it must: ErrShort, at the line after
// its last checkpoint, the first that nothing vouches for.
func (w *walker) unvouched() *Break {
	return &Break{Line: w.vouchedLine + 1, Problem: ErrShort}
}

// follows reports whether l follows the last line that checks: the next number, after its hash; or, at the journal's
// start, number 1 after 64 zeros, or a checkpoint, which starts a compacted journal.
func (w *walker) follows(l line) bool {
	if w.report.Lines == 0 {
		return l.Seq == 1 && l.Prev == genesis || l.Op == opCheckpoint
	}
	return l.Seq == w.report.Last.Seq+1 && l.Prev == w.report.Last.Hash
}

// broken is a break at the line read last.
func (w *walker) broken(problem Error) *Break {
	return &Break{Line: w.line, Problem: problem}
}
