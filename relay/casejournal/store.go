package casejournal

import (
	"crypto/ed25519"
	"io"
	"strconv"
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/keyfile"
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
	// ErrShort is a journal that falls short of the last line the store wrote, so the store vouches for it only up to
	// its last checkpoint: lines were removed from its end, or added before that line, or changed after that
	// checkpoint and hashed and chained again; or a compacted journal that ends before its snapshot's checkpoint.
	ErrShort Error = "casejournal: a journal that doesn't end with the last line written"
	// ErrNoCase is a ticket number no case in the store has.
	ErrNoCase Error = "casejournal: no case has the ticket number"
	// ErrDuplicate is a case whose ticket number a case in the store has already.
	ErrDuplicate Error = "casejournal: a case whose ticket number another case has"
	// ErrFull is a case, or a trace, past what the store keeps: Options.MaxCases cases, or Options.MaxTraces traces.
	ErrFull Error = "casejournal: as many cases, or traces, as the store keeps"
	// ErrActor is an actor a change can't be by: one that isn't a member of staff or a module, as Actor says, or the
	// journal's own, which writes the store's own lines alone.
	ErrActor Error = "casejournal: not an actor: staff or system, a colon, and a name of ASCII letters, digits, " +
		"and - _ . or :, 128 bytes in all, never the journal's own"
	// ErrShredded is a case whose material has been shredded already.
	ErrShredded Error = "casejournal: a case shredded already"
	// ErrInQueue is a referral to the staff queue the case is in already.
	ErrInQueue Error = "casejournal: a case in that staff queue already"
	// ErrNoOp is the zero Op, which changes nothing.
	ErrNoOp Error = "casejournal: no op"
)

// DefaultMaxCases is the most cases a store keeps when its options give no other.
const DefaultMaxCases = 100_000

// DefaultMaxTraces is the most traces a store keeps, every case's together, when its options give no other.
const DefaultMaxTraces = 1_000_000

// Options say where a store keeps its journal, and what it takes from the program.
type Options struct {
	// Dir is the folder the journal is in. It must be there already, and be the program's own.
	Dir string
	// Name is the journal's file name in Dir.
	Name string
	// Now is the time each line is written at; nil means time.Now. The store writes no line at a time before 1970: a
	// call that would is refused, with cases.BadTime, or for OpenCase with cases.Open's refusal.
	Now func() time.Time
	// Table is the clocks a case opens on, by its class (package cases); nil opens every case on no clock.
	//
	// Bound: fixed, the classes the operator's table gives.
	Table cases.Table
	// MaxCases is the most cases the store keeps, each in its index, in memory, for good: once it keeps that many,
	// OpenCase refuses another with ErrFull, so an intake flooded with reports stops opening cases rather than the
	// program running out of memory. A journal that holds more still opens. Zero means DefaultMaxCases.
	MaxCases int
	// MaxTraces is the most traces the store keeps, every case's together, each value of each case once: a case's
	// opening, or a Trace, that would take it past that is refused with ErrFull. Zero means DefaultMaxTraces.
	MaxTraces int
	// AuditKey is the key the store signs its checkpoints with, from its key file (package keyfile): an Ed25519
	// private key, as PKCS #8 in PEM, as `openssl genpkey -algorithm ed25519` writes it. The store won't open without
	// it.
	AuditKey keyfile.Key
	// Retired are the public halves of audit keys that signed the journal's checkpoints before AuditKey replaced
	// them, so a journal still checks after its key is changed; nil when the key never has been. A retired key's
	// checkpoint after one of AuditKey's is ErrSignature: once replaced, a key signs nothing more.
	Retired []ed25519.PublicKey
	// Files are where the journal is kept, as package journal takes them; nil means the system's own.
	Files journal.Files
	// Random is where a new journal's generation and salt come from, as package journal takes it; nil means
	// crypto/rand.
	Random io.Reader
	// Log takes a line for each thing the store recovers from: what package journal writes; how many lines Open found
	// after the journal's last checkpoint, as a crash leaves them, which it takes unsigned for the next checkpoint to
	// sign; and a checkpoint that couldn't be written, which the next line tries again. A line never holds a line of the
	// journal. Nil means none.
	Log func(line string)
}

// Store is a journal of cases, and the index of them it makes. Several goroutines may use it at once: each change
// waits for the one before it to be written.
type Store struct {
	journal *journal.Journal[line]
	now     func() time.Time
	// Bound: fixed, Options.Table.
	table     cases.Table
	maxCases  int
	maxTraces int
	signer    signer
	keys      keyring
	log       func(line string)

	lock         sync.RWMutex
	index        *index
	head         Point     // the last line written, or the zero Point before the first
	checkpointed line      // the last checkpoint written, or the zero line before the first
	first        time.Time // when the journal's first line was written
	// unsettled is a failed compaction's closing checkpoint, while the store can't tell whether the journal in place
	// ends with it or with head; nil when it can.
	unsettled *line
	closed    bool // Close has closed the journal
}

// Open opens the store whose journal o names, making the journal when it isn't there, and rebuilds the index from
// it. It refuses an audit key that isn't one (ErrAuditKey); with a *Break, a journal that doesn't check (see the
// package's documentation); and with package journal's refusals, a file it can't keep. Lines after the journal's last
// checkpoint are taken as they check, and the next checkpoint signs them; it logs how many there are.
func Open(o Options) (*Store, error) {
	if o.Now == nil {
		o.Now = time.Now
	}
	if o.MaxCases <= 0 {
		o.MaxCases = DefaultMaxCases
	}
	if o.MaxTraces <= 0 {
		o.MaxTraces = DefaultMaxTraces
	}
	audit, err := signerOf(o.AuditKey)
	if err != nil {
		return nil, err
	}
	keys, err := keyringOf(audit, o.Retired)
	if err != nil {
		return nil, err
	}
	j, err := journal.Open[line](journal.Options{Dir: o.Dir, Name: o.Name, Files: o.Files, Random: o.Random,
		Log: o.Log})
	if err != nil {
		return nil, err
	}
	walk := newWalker(keys)
	if err = walk.replay(j); err == nil {
		err = walk.ended()
	}
	if err != nil {
		j.Close()
		return nil, err
	}
	if unsigned := walk.report.Lines - walk.vouched.Lines; unsigned > 0 && o.Log != nil {
		o.Log("casejournal: lines after the last checkpoint, taken unsigned for the next to sign: " +
			strconv.Itoa(unsigned))
	}
	return &Store{journal: j, now: o.Now, table: o.Table, maxCases: o.MaxCases, maxTraces: o.MaxTraces, signer: audit,
		keys: keys, log: o.Log, index: walk.index, head: walk.report.Last, checkpointed: walk.checkpoint,
		first: walk.first.At}, nil
}

// OpenCase opens c, as cases.Open does at the store's time on its table, writes the line that opens it, by the
// actor by, and gives the case file it makes. It refuses an actor a change can't be by (ErrActor), a case whose
// ticket number another case in the store has (ErrDuplicate), a case past Options.MaxCases, or one whose subject's
// traces would take the store past Options.MaxTraces (ErrFull), and with cases.Open's refusals, a case it can't open.
func (s *Store) OpenCase(c cases.Case, by Actor) (CaseFile, error) {
	if !by.mayChange() {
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
// and gives the case file it makes. It refuses an actor a change can't be by (ErrActor), the zero Op (ErrNoOp), a
// number no case has (ErrNoCase), a Trace whose new values would take the store past Options.MaxTraces (ErrFull), and
// with the case's own refusal, an op the case doesn't allow, such as a move the states don't. A refused op writes
// nothing.
func (s *Store) Apply(n cases.TicketNumber, op Op, by Actor) (CaseFile, error) {
	if !by.mayChange() {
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

// Checkpoint signs the lines written since the last checkpoint with a checkpoint at the store's time, and writes
// nothing when there are none. The store makes one by itself after every thousandth line since the last, and after
// the first line written an hour or more after the last, or after the journal's first line when it has none. So a
// program that may write nothing for an hour calls Checkpoint on a timer, every hour, to sign its last lines within
// that time.
func (s *Store) Checkpoint() error {
	s.lock.Lock()
	defer s.lock.Unlock()
	if err := s.writable(); err != nil {
		return err
	}
	if s.head.Seq == s.checkpointed.Seq {
		return nil
	}
	return s.appendLine(s.checkpointLine())
}

// Close signs the lines written since the last checkpoint, as Checkpoint does, and closes the store's journal, even
// when the checkpoint fails. After it, OpenCase, Apply, Checkpoint, Compact, Verify and Close write and read nothing,
// and return package journal's ErrClosed for what they don't refuse first, such as an actor a change can't be by;
// Get, Query and Queue answer from the cases as they stood.
func (s *Store) Close() error {
	s.lock.Lock()
	defer s.lock.Unlock()
	if s.closed {
		return journal.ErrClosed
	}
	s.closed = true
	var err error
	if s.head.Seq != s.checkpointed.Seq {
		err = s.appendLine(s.checkpointLine())
	}
	if closeErr := s.journal.Close(); err == nil {
		err = closeErr
	}
	return err
}

// time is the store's time, kept to the second, in UTC, as a line holds it.
func (s *Store) time() time.Time {
	return time.Unix(s.now().Unix(), 0).UTC()
}

// write appends l, an op's line, when the index takes it, and keeps the case file it makes, which it gives; then it
// makes a checkpoint when one is due, logging one that fails, which the next line tries again. The caller holds the
// lock.
func (s *Store) write(l line) (CaseFile, error) {
	if err := s.writable(); err != nil {
		return CaseFile{}, err
	}
	file, err := s.index.next(l)
	if err != nil {
		return CaseFile{}, err
	}
	added := s.index.added(file)
	if !s.index.has(file.Number) && len(s.index.files) >= s.maxCases || added > 0 && s.index.traces+added > s.maxTraces {
		return CaseFile{}, ErrFull
	}
	if err := s.appendLine(l); err != nil {
		return CaseFile{}, err
	}
	s.index.put(file)
	if s.isCheckpointDue() {
		if err := s.appendLine(s.checkpointLine()); err != nil && s.log != nil {
			s.log("casejournal: a checkpoint couldn't be written, and the next line tries again: " + err.Error())
		}
	}
	return file.clone(), nil
}

// writable readies the store to write: it returns package journal's ErrClosed once Close has closed it, and after a
// compaction that failed, settles which journal is in place, or returns settle's error. The caller holds the lock.
func (s *Store) writable() error {
	if s.closed {
		return journal.ErrClosed
	}
	return s.settle()
}

// isCheckpointDue reports whether a checkpoint is due after the last line written: lines were written since the last
// checkpoint, a thousand of them, or the last an hour or more after the last checkpoint, or after the journal's first
// line when it has none. The caller holds the lock.
func (s *Store) isCheckpointDue() bool {
	since := s.head.Seq - s.checkpointed.Seq
	base := s.checkpointed.time()
	if s.checkpointed.Seq == 0 {
		base = s.first
	}
	return since > 0 && (since >= checkpointEvery || s.head.At.Sub(base) >= checkpointInterval)
}

// checkpointLine is a checkpoint at the store's time, not yet sealed.
func (s *Store) checkpointLine() line {
	return line{At: s.time().Unix(), Actor: journalActor, Op: opCheckpoint}
}

// appendLine seals l after the last line written, appends it to the journal, and moves the store's head to it. The
// caller holds the lock.
func (s *Store) appendLine(l line) error {
	l, err := s.sealed(l, s.head)
	if err != nil {
		return err
	}
	if err := s.journal.Append(l); err != nil {
		return err
	}
	s.moved(l)
	return nil
}

// sealed is l numbered and linked to follow the line at after, signed when it's a checkpoint, and hashed. Every line
// the store writes is sealed, so it alone refuses one at a time a line can't hold (cases.BadTime), as a clock before
// 1970 gives, before the line is signed or hashed.
func (s *Store) sealed(l line, after Point) (line, error) {
	if !isTime(l.At) {
		return line{}, cases.BadTime
	}
	l.Seq, l.Prev = after.Seq+1, after.Hash
	if after.Seq == 0 {
		l.Prev = genesis
	}
	var err error
	if l.Op == opCheckpoint {
		if l, err = s.signer.signed(l); err != nil {
			return line{}, err
		}
	}
	l.Hash, err = l.hashOf()
	return l, err
}

// moved moves the store's head to l, a line it has written. The caller holds the lock.
func (s *Store) moved(l line) {
	if s.head.Seq == 0 {
		s.first = l.time()
	}
	s.head = l.point()
	if l.Op == opCheckpoint {
		s.checkpointed = l
	}
}
