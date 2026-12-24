package casejournal

import (
	"io"
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/journal"
)

// Error is a refusal of the package's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

const (
	// ErrDamaged is a line that doesn't read as one the store writes, or whose op doesn't apply to the cases the
	// lines before it make, such as a move the states don't allow.
	ErrDamaged Error = "casejournal: a line that isn't one the store writes"
	// ErrEdited is a line whose hash isn't the hash of what it holds: it was changed after it was written.
	ErrEdited Error = "casejournal: a line whose hash isn't its own: it was changed"
	// ErrUnlinked is a line that doesn't follow the line before it, by its number and its prev: a line was removed,
	// moved or added, or the journal's first lines are missing.
	ErrUnlinked Error = "casejournal: a line that doesn't follow the one before it"
	// ErrShort is a journal that ends before the last line the store wrote: lines were removed from its end.
	ErrShort Error = "casejournal: a journal that ends before the last line written"
	// ErrNoCase is a ticket number no case in the store has.
	ErrNoCase Error = "casejournal: no case has the ticket number"
	// ErrDuplicate is a case whose ticket number a case in the store has already.
	ErrDuplicate Error = "casejournal: a case whose ticket number another case has"
	// ErrActor is an actor that isn't 1 to 128 ASCII letters, digits, and - _ . or :.
	ErrActor Error = "casejournal: not an actor: 1 to 128 ASCII letters, digits, and - _ . or :"
	// ErrNoOp is the zero Op, which changes nothing.
	ErrNoOp Error = "casejournal: no op"
)

// Options say where a store keeps its journal, and what it takes from the program.
type Options struct {
	// Dir is the folder the journal is in. It must be there already, and be the program's own.
	Dir string
	// Name is the journal's file name in Dir.
	Name string
	// Now is the time each line is written at; nil means time.Now.
	Now func() time.Time
	// Table is the clocks a case opens on, by its class (package cases); nil opens every case on no clock.
	Table cases.Table
	// Files are where the journal is kept, as package journal takes them; nil means the system's own.
	Files journal.Files
	// Random is where a new journal's generation and salt come from, as package journal takes it; nil means
	// crypto/rand.
	Random io.Reader
	// Log takes a line for each thing the journal recovers from, as package journal writes them; nil means none.
	Log func(line string)
}

// Store is a journal of cases, and the index of them it makes. Several goroutines may use it at once: each change
// waits for the one before it to be written.
type Store struct {
	journal *journal.Journal[line]
	now     func() time.Time
	table   cases.Table

	lock  sync.RWMutex
	index *index
	head  Point // the last line written, or the zero Point before the first
}

// Open opens the store whose journal o names, making the journal when it isn't there, and rebuilds the index from
// it. It refuses, with a *Break, a journal that doesn't check (see the package's documentation), and returns package
// journal's refusals of its file.
func Open(o Options) (*Store, error) {
	if o.Now == nil {
		o.Now = time.Now
	}
	j, err := journal.Open[line](journal.Options{Dir: o.Dir, Name: o.Name, Files: o.Files, Random: o.Random,
		Log: o.Log})
	if err != nil {
		return nil, err
	}
	walk := newWalker()
	if err := walk.replay(j); err != nil {
		j.Close()
		return nil, err
	}
	return &Store{journal: j, now: o.Now, table: o.Table, index: walk.index, head: walk.report.Last}, nil
}

// OpenCase opens c, as cases.Open does at the store's time on its table, writes the line that opens it, by the
// actor by, and gives the case file it makes. It refuses an actor that isn't one (ErrActor), a case whose ticket
// number another case in the store has (ErrDuplicate), and with cases.Open's refusals, a case it can't open.
func (s *Store) OpenCase(c cases.Case, by Actor) (CaseFile, error) {
	if !by.isValid() {
		return CaseFile{}, ErrActor
	}
	s.lock.Lock()
	defer s.lock.Unlock()
	at := s.time()
	opened, err := cases.Open(c, at, s.table)
	if err != nil {
		return CaseFile{}, err
	}
	data, err := encode(opened)
	if err != nil {
		return CaseFile{}, err
	}
	return s.write(line{At: at.Unix(), Actor: by, Op: opOpen, Case: cases.TicketNumberOf(opened.ID).String(),
		Data: data})
}

// Apply makes the change op to the case numbered n, at the store's time, by the actor by: it writes the op's line,
// and gives the case file it makes. It refuses an actor that isn't one (ErrActor), the zero Op (ErrNoOp), a number
// no case has (ErrNoCase), and with the case's own refusal, an op the case doesn't allow, such as a move the states
// don't. A refused op writes nothing.
func (s *Store) Apply(n cases.TicketNumber, op Op, by Actor) (CaseFile, error) {
	if !by.isValid() {
		return CaseFile{}, ErrActor
	}
	data, err := op.data()
	if err != nil {
		return CaseFile{}, err
	}
	s.lock.Lock()
	defer s.lock.Unlock()
	return s.write(line{At: s.time().Unix(), Actor: by, Op: op.name, Case: n.String(), Data: data})
}

// Get gives the case numbered n, and whether the store has one.
func (s *Store) Get(n cases.TicketNumber) (CaseFile, bool) {
	s.lock.RLock()
	defer s.lock.RUnlock()
	file, found := s.index.files[n]
	return file.clone(), found
}

// Close closes the store's journal. Every call after it returns package journal's ErrClosed.
func (s *Store) Close() error {
	s.lock.Lock()
	defer s.lock.Unlock()
	return s.journal.Close()
}

// time is the store's time, kept to the second, in UTC, as a line holds it.
func (s *Store) time() time.Time {
	return time.Unix(s.now().Unix(), 0).UTC()
}

// write numbers l after the last line written and hashes it, then, when the index takes it, appends it to the
// journal and keeps the case file it makes, which it gives. The caller holds the lock.
func (s *Store) write(l line) (CaseFile, error) {
	l.Seq, l.Prev = s.head.Seq+1, s.head.Hash
	if s.head.Seq == 0 {
		l.Prev = genesis
	}
	if !isTime(l.At) {
		return CaseFile{}, cases.BadTime
	}
	file, err := s.index.next(l)
	if err != nil {
		return CaseFile{}, err
	}
	if l.Hash, err = l.hashOf(); err != nil {
		return CaseFile{}, err
	}
	if err := s.journal.Append(l); err != nil {
		return CaseFile{}, err
	}
	s.index.put(file)
	s.head = l.point()
	return file.clone(), nil
}
