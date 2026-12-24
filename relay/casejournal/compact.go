package casejournal

import (
	"cmp"
	"maps"
	"slices"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// snapshotData is a snapshot's data: a case file as it stands.
type snapshotData struct {
	Case     *cases.Case `json:"case"`
	Traces   *Traces     `json:"traces,omitempty"`
	Shredded int64       `json:"shredded,omitempty"`
}

// snapshotOf is the snapshot's data that holds file.
func snapshotOf(file CaseFile) snapshotData {
	data := snapshotData{Case: &file.Case}
	if !file.Traces.isEmpty() {
		data.Traces = &file.Traces
	}
	if !file.Shredded.IsZero() {
		data.Shredded = file.Shredded.Unix()
	}
	return data
}

// Compact replaces the journal's lines with a snapshot of the cases as they stand, so the journal opens without
// reading every change since it began. It signs the lines written since the last checkpoint first; then the new
// journal holds that checkpoint as it was, a snapshot line for each case, in the order of their ticket numbers, and a
// checkpoint that signs them. So the compacted journal still checks from its first line, which follows the old
// journal's last, and the old journal's history is vouched for by that checkpoint, though no longer held: a program
// whose operator keeps the history copies the file before it compacts. It writes nothing for an empty journal.
//
// The new journal is written beside the old one and put in its place in one step, as package journal compacts, so a
// crash leaves the old journal or the new one, never a mix. An error leaves one of them in place, by the step that
// failed: the old one, with its last lines signed, when the new one couldn't be written or renamed, and the new one
// when the folder couldn't be synced after the rename. The store reads the file back to tell which, and appends after
// whichever it is. Until it can tell, it writes nothing: each change, checkpoint and compaction reads the file again,
// and returns the error reading it, or ErrShort's *Break for a file that ends with neither.
func (s *Store) Compact() error {
	s.lock.Lock()
	defer s.lock.Unlock()
	if err := s.writable(); err != nil {
		return err
	}
	if s.head.Seq == 0 {
		return nil
	}
	if s.head.Seq != s.checkpointed.Seq {
		if err := s.appendLine(s.checkpointLine()); err != nil {
			return err
		}
	}
	snapshot := []line{s.checkpointed}
	files := slices.SortedFunc(maps.Values(s.index.files), func(a, b CaseFile) int {
		return cmp.Compare(a.Number.String(), b.Number.String())
	})
	at := s.time().Unix()
	for _, file := range files {
		data, err := encode(snapshotOf(file))
		if err != nil {
			return err
		}
		l, err := s.sealed(line{At: at, Actor: journalActor, Op: opSnapshot, Case: file.Number.String(), Data: data},
			snapshot[len(snapshot)-1].point())
		if err != nil {
			return err
		}
		snapshot = append(snapshot, l)
	}
	closing, err := s.sealed(line{At: at, Actor: journalActor, Op: opCheckpoint}, snapshot[len(snapshot)-1].point())
	if err != nil {
		return err
	}
	snapshot = append(snapshot, closing)
	if err := s.journal.Compact(slices.Values(snapshot)); err != nil {
		s.unsettled = &closing
		_ = s.settle() // one that can't read the file leaves it to the next change
		return err
	}
	s.moved(closing)
	return nil
}

// settle tells, after a compaction that failed, which journal is in place: the old one, which ends with the store's
// head, or the compacted one, which ends with the compaction's closing checkpoint, to which it moves the head. It
// reads the file to tell, and returns the error reading it, or ErrShort's *Break for a file that ends with neither,
// leaving the question to the next call; nil once the store can tell, or when no compaction has failed. The caller
// holds the lock.
func (s *Store) settle() error {
	if s.unsettled == nil {
		return nil
	}
	walk := newWalker(s.keys)
	if err := walk.replay(s.journal); err != nil {
		return err
	}
	if !s.isWrittenBy(walk) {
		return walk.unvouched()
	}
	if walk.endsWith(s.unsettled.point()) {
		s.moved(*s.unsettled)
	}
	s.unsettled = nil
	return nil
}

// isWrittenBy reports whether the journal walked ends with the last line the store wrote: its head, or, after a
// compaction that failed, while the store can't tell which journal is in place, the compaction's closing checkpoint.
// The caller holds the lock, to read or to write.
func (s *Store) isWrittenBy(walk *walker) bool {
	return walk.endsWith(s.head) || s.unsettled != nil && walk.endsWith(s.unsettled.point())
}

// snapshotted is the case file a snapshot line makes: the case it holds, under the line's number, which no case in
// the index has.
func (x *index) snapshotted(l line) (CaseFile, error) {
	var data snapshotData
	if err := strict.Decode(l.Data, &data); err != nil {
		return CaseFile{}, err
	}
	if data.Case == nil {
		return CaseFile{}, ErrDamaged
	}
	file := CaseFile{Number: cases.TicketNumberOf(data.Case.ID), Case: *data.Case, Traces: tracesOf(data.Case.Subject)}
	if data.Traces != nil {
		if !data.Traces.isValid(0) {
			return CaseFile{}, ErrDamaged
		}
		file.Traces = file.Traces.merged(*data.Traces)
	}
	if data.Shredded != 0 {
		file.Shredded = time.Unix(data.Shredded, 0).UTC()
	}
	isKept := file.Case.Reporter != "" || len(file.Case.Evidence) > 0
	switch {
	case file.Number.String() != l.Case, !isTime(data.Shredded), data.Shredded != 0 && isKept:
		return CaseFile{}, ErrDamaged
	case x.has(file.Number):
		return CaseFile{}, ErrDuplicate
	}
	return file, nil
}
