package casejournal

import (
	"slices"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// CaseFile is a case as the store holds it.
type CaseFile struct {
	// Number is the case's ticket number, which the store knows it by.
	Number cases.TicketNumber
	// Case is the case as it stands. Once shredded, it names no reporter and no evidence.
	Case cases.Case
	// Shredded is when the case's material in the sealed store was shredded; the zero time while it's kept.
	Shredded time.Time
}

// clone is a copy of f that shares nothing with it, so what a caller does to it never reaches the index.
func (f CaseFile) clone() CaseFile {
	f.Case.Evidence = slices.Clone(f.Case.Evidence)
	f.Case.Trail = slices.Clone(f.Case.Trail)
	return f
}

// index is the cases the journal's lines have opened, as they stand, by ticket number.
type index struct {
	files map[cases.TicketNumber]CaseFile
}

// newIndex is an index of no cases.
func newIndex() *index {
	return &index{files: map[cases.TicketNumber]CaseFile{}}
}

// next is the case file l makes, leaving the index as it is, so a line is applied the same way as it's written and as
// it's read. It returns the refusal of an op that doesn't apply: ErrNoCase, ErrDuplicate, or the case's own.
func (x *index) next(l line) (CaseFile, error) {
	switch l.Op {
	case opOpen:
		return x.opened(l)
	case opMove:
		file, err := x.named(l)
		if err != nil {
			return CaseFile{}, err
		}
		var data moveData
		if err := strict.Decode(l.Data, &data); err != nil {
			return CaseFile{}, err
		}
		file.Case, err = file.Case.Move(data.To, l.time())
		return file, err
	case opShred:
		file, err := x.named(l)
		switch {
		case err != nil:
			return CaseFile{}, err
		case len(l.Data) > 0:
			return CaseFile{}, ErrDamaged
		case !file.Shredded.IsZero():
			return CaseFile{}, ErrShredded
		}
		file.Case.Reporter, file.Case.Evidence, file.Shredded = "", nil, l.time()
		return file, nil
	case opSnapshot:
		return x.snapshotted(l)
	}
	return CaseFile{}, ErrNoOp
}

// opened is the case file an open line makes: its case opened at the line's time, under the line's number, which no
// case in the index has.
func (x *index) opened(l line) (CaseFile, error) {
	c, err := cases.ParseCase(l.Data)
	if err != nil {
		return CaseFile{}, err
	}
	number := cases.TicketNumberOf(c.ID)
	switch {
	case number.String() != l.Case, len(c.Trail) != 1, !c.Opened().Equal(l.time()):
		return CaseFile{}, ErrDamaged
	case x.has(number):
		return CaseFile{}, ErrDuplicate
	}
	return CaseFile{Number: number, Case: c}, nil
}

// named is the case file of the case l names, ErrNoCase when the index has none.
func (x *index) named(l line) (CaseFile, error) {
	number, err := cases.ParseTicketNumber(l.Case)
	if err != nil || number.String() != l.Case {
		return CaseFile{}, ErrDamaged
	}
	file, found := x.files[number]
	if !found {
		return CaseFile{}, ErrNoCase
	}
	return file, nil
}

// has reports whether the index has a case numbered n.
func (x *index) has(n cases.TicketNumber) bool {
	_, found := x.files[n]
	return found
}

// put keeps file in the index, in place of any with its number.
func (x *index) put(file CaseFile) {
	x.files[file.Number] = file
}
