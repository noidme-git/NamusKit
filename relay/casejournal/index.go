package casejournal

import (
	"iter"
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
	// Traces are what the case's subject is known by: those its subject gives by itself, and those Trace added.
	Traces Traces
	// Shredded is when the case's material in the sealed store was shredded; the zero time while it's kept.
	Shredded time.Time
	// Queue is the staff queue the case is in, as Refer last referred it; empty for the general queue, where every
	// case opens.
	Queue string
}

// clone is a copy of f that shares nothing with it, so what a caller does to it never reaches the index.
func (f CaseFile) clone() CaseFile {
	f.Case.Evidence = slices.Clone(f.Case.Evidence)
	f.Case.Trail = slices.Clone(f.Case.Trail)
	f.Traces = Traces{}.merged(f.Traces)
	return f
}

// index is the cases the journal's lines have opened, as they stand, by ticket number, and by each of their traces.
//
// Bound: Options.MaxCases cases and Options.MaxTraces traces, past which the store refuses a line that would add one
// (ErrFull), as TestTheStoreKeepsToItsBounds shows.
type index struct {
	files  map[cases.TicketNumber]CaseFile
	traced map[trace]map[cases.TicketNumber]bool
	traces int // each value of each case's traces, once: what traced holds in all
}

// trace is one value of a case's traces, and its kind.
type trace struct {
	kind  traceKind
	value string
}

// traceKind is a kind of trace.
type traceKind int

// The kinds of trace.
const (
	traceOwner traceKind = iota
	traceDevice
	traceBlob
)

// newIndex is an index of no cases.
func newIndex() *index {
	return &index{files: map[cases.TicketNumber]CaseFile{}, traced: map[trace]map[cases.TicketNumber]bool{}}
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
	case opTrace:
		file, err := x.named(l)
		if err != nil {
			return CaseFile{}, err
		}
		var data Traces
		if err := strict.Decode(l.Data, &data); err != nil {
			return CaseFile{}, err
		}
		if !data.isValid(mostTraces) {
			return CaseFile{}, ErrTrace
		}
		file.Traces = file.Traces.merged(data)
		return file, nil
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
	case opRefer:
		file, err := x.named(l)
		if err != nil {
			return CaseFile{}, err
		}
		var data referData
		switch err := strict.Decode(l.Data, &data); {
		case err != nil:
			return CaseFile{}, err
		case data.Queue == nil:
			return CaseFile{}, ErrDamaged
		case !isStaffQueue(*data.Queue):
			return CaseFile{}, ErrQueue
		case *data.Queue == file.Queue:
			return CaseFile{}, ErrInQueue
		}
		file.Queue = *data.Queue
		return file, nil
	case opEvidence:
		file, err := x.named(l)
		if err != nil {
			return CaseFile{}, err
		}
		var data evidenceData
		if err := strict.Decode(l.Data, &data); err != nil {
			return CaseFile{}, err
		}
		if len(data.Refs) == 0 || len(data.Refs) > mostEvidence {
			return CaseFile{}, ErrEvidence
		}
		if file.Case, err = file.Case.WithEvidence(data.Refs...); err != nil {
			return CaseFile{}, ErrEvidence
		}
		file.Shredded = time.Time{}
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
	return CaseFile{Number: number, Case: c, Traces: tracesOf(c.Subject)}, nil
}

// named is the case file of the case l names, ErrNoCase when the index has none. A line names its case as the store
// writes a ticket number, and is ErrDamaged when it doesn't.
func (x *index) named(l line) (CaseFile, error) {
	var number cases.TicketNumber
	if err := number.UnmarshalText([]byte(l.Case)); err != nil {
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

// put keeps file in the index, in place of any with its number, under each of its traces.
func (x *index) put(file CaseFile) {
	x.files[file.Number] = file
	for at := range traceValues(file.Traces) {
		if x.traced[at] == nil {
			x.traced[at] = map[cases.TicketNumber]bool{}
		}
		if !x.traced[at][file.Number] {
			x.traced[at][file.Number] = true
			x.traces++
		}
	}
}

// added is how many traces file would add to the index: the values of its traces the index doesn't hold for it.
func (x *index) added(file CaseFile) int {
	added := 0
	for at := range traceValues(file.Traces) {
		if !x.traced[at][file.Number] {
			added++
		}
	}
	return added
}

// traceValues gives each value of t, with its kind.
func traceValues(t Traces) iter.Seq[trace] {
	return func(yield func(trace) bool) {
		for _, kind := range []struct {
			kind   traceKind
			values []string
		}{{traceOwner, t.Owners}, {traceDevice, t.Devices}, {traceBlob, t.Blobs}} {
			for _, value := range kind.values {
				if !yield(trace{kind.kind, value}) {
					return
				}
			}
		}
	}
}
