package sealed

import (
	"crypto/cipher"
	"crypto/hpke"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/keyfile"
)

// Error is a refusal of the store's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

const (
	// ErrRetention is a schedule without a retention: no kind at all, or a kind kept for no time. There is no
	// default retention: the instance gives each kind it keeps one, and the store won't open without it.
	ErrRetention Error = "sealed: no retention: the instance's schedule gives each kind a retention above zero"
	// ErrKind is a kind the schedule doesn't name, or a schedule with a kind that isn't one: a name that isn't 1 to
	// 64 ASCII letters, digits, and - _ or ., a class that isn't Online or Offline, or a name given twice.
	ErrKind Error = "sealed: a kind the schedule doesn't name"
	// ErrKey is a key the store needs and doesn't have, or one that isn't a key: a master key, for a schedule with an
	// Online kind, or an evidence key's private half, for OpenRecord, that isn't 32 bytes its file holds as 64 hex
	// digits and a newline; or an evidence key, for a schedule with an Offline kind, that isn't an X25519 public key's
	// 32 bytes.
	ErrKey Error = "sealed: a key the store needs is missing or isn't a key"
	// ErrNotFound is a reference to no object the store put.
	ErrNotFound Error = "sealed: no such object"
	// ErrShredded is a reference to an object a sweep shredded.
	ErrShredded Error = "sealed: the object was shredded"
	// ErrHold is a hold that ends at the store's time or before it, which would hold nothing.
	ErrHold Error = "sealed: a hold that has already ended"
	// ErrClass is an object of the other class: Get opens Online objects, and Record gives out Offline ones.
	ErrClass Error = "sealed: an object of the other class"
	// ErrAuthentication is an object whose files don't open, or a record OpenRecord doesn't open: changed, or sealed
	// under another key. No bytes come back.
	ErrAuthentication Error = "sealed: the object doesn't open"
	// ErrDamaged is an index with a line that isn't one the store writes, or that doesn't follow from the lines
	// before it. Open names its line, counted from 1 for the journal's header, and never its text.
	ErrDamaged Error = "sealed: the index is damaged"
	// ErrClosed is a store used after Close.
	ErrClosed Error = "sealed: closed"
)

// Class is how the store seals the objects of a kind, and so who can open them.
type Class string

// The classes.
const (
	// Online is case material, which the store opens for staff: each object under its own AES-256-GCM data key, which
	// the master key wraps. Sweep shreds an object by deleting its data key.
	Online Class = "online"
	// Offline is material kept for the law, sealed with HPKE to an evidence key whose private half the operator
	// keeps off the server, so the store can't open it. Record gives it out, and OpenRecord opens it where that key
	// is. Sweep deletes it.
	Offline Class = "offline"
)

// Kind is one kind of material the store keeps, as the instance's schedule gives it.
type Kind struct {
	// Name is the kind's name, as Put takes it: 1 to 64 ASCII letters, digits, and - _ or ., such as "proof".
	Name string
	// Class is how its objects are sealed.
	Class Class
	// Retention is how long an object of the kind is kept after it's put.
	Retention time.Duration
}

// Ref references an object the store keeps: 32 lowercase hex digits, random, so it names nothing and can't carry the
// object's contents. It fits where a case keeps a reference to sealed material.
type Ref string

// Actor is who reads an object: "staff:" and the identity the operator's access system gives a member of staff, or
// "system:" and the name of one of the operator's modules, as "system:auto-hold".
type Actor string

// Record is an Offline object as the store keeps it, sealed to the evidence key: what Record gives out, for the
// holder of the evidence key's private half to open with OpenRecord.
type Record struct {
	// Ref is the object's reference.
	Ref Ref
	// Kind is its kind.
	Kind string
	// At is when it was put, to the second.
	At time.Time
	// Sealed is its sealed bytes.
	Sealed []byte
}

// Options say where a store is kept, what it keeps, and what it takes from the program.
type Options struct {
	// Dir is the folder the store's files are in. It must be there already.
	Dir string
	// Kinds are the instance's schedule: each kind of material the store keeps, its class and its retention.
	Kinds []Kind
	// MasterKey wraps the data keys of Online objects: 32 bytes, its file holding them as 64 hex digits and a
	// newline. A schedule with an Online kind needs it.
	MasterKey keyfile.Key
	// EvidenceKey is the public half of the key Offline objects are sealed to: an X25519 public key's 32 bytes. A
	// schedule with an Offline kind needs it. Its private half stays with the operator, off the server.
	EvidenceKey []byte
	// Now is the time; nil means the system's clock.
	Now func() time.Time
	// Log takes a line for each thing the store recovers from; nil means none. A line gives a count, never an
	// object, a reference or a key.
	Log func(line string)
}

// Store is an evidence store, open. Several goroutines may use it at once.
type Store struct {
	kinds    map[string]Kind
	master   cipher.AEAD    // nil without a master key
	evidence hpke.PublicKey // nil without an evidence key
	now      func() time.Time
	objects  string // the folder of sealed bytes
	keys     string // the folder of wrapped data keys

	lock  sync.Mutex
	index *journal.Journal[line] // nil once closed
	head  string                 // the hash of the index's last line
	held  map[Ref]*object
}

// object is what the index says of an object.
type object struct {
	kind     string
	class    Class
	at       time.Time // when it was put
	until    time.Time // when its retention and its holds end
	sum      string    // the SHA-256 of its sealed bytes
	shredded bool
}

// hold keeps the object until at least until.
func (o *object) hold(until time.Time) {
	if until.After(o.until) {
		o.until = until
	}
}

// Open opens the store o describes, making a new one when its folder holds none. It removes every file the index
// doesn't name, such as one a crash in the middle of Put left. It refuses a schedule without a retention
// (ErrRetention) or with a kind that isn't one (ErrKind), a key a schedule needs and doesn't have (ErrKey), and an
// index that's damaged (ErrDamaged).
func Open(o Options) (*Store, error) {
	if len(o.Kinds) == 0 {
		return nil, ErrRetention
	}
	kinds := map[string]Kind{}
	classes := map[Class]bool{}
	for _, k := range o.Kinds {
		if k.Retention <= 0 {
			return nil, ErrRetention
		}
		if _, twice := kinds[k.Name]; twice || !isName(k.Name, 64) || k.Class != Online && k.Class != Offline {
			return nil, ErrKind
		}
		kinds[k.Name] = k
		classes[k.Class] = true
	}
	s := &Store{kinds: kinds, now: o.Now, held: map[Ref]*object{}}
	if s.now == nil {
		s.now = time.Now
	}
	var err error
	if s.master, err = masterAEAD(o.MasterKey); err != nil {
		return nil, err
	}
	if s.evidence, err = evidencePublicKey(o.EvidenceKey); err != nil {
		return nil, err
	}
	if classes[Online] && s.master == nil || classes[Offline] && s.evidence == nil {
		return nil, ErrKey
	}
	if s.objects, err = makeFolder(o.Dir, objectsFolder); err != nil {
		return nil, err
	}
	if s.keys, err = makeFolder(o.Dir, keysFolder); err != nil {
		return nil, err
	}
	index, err := journal.Open[line](journal.Options{Dir: o.Dir, Name: indexName, Log: o.Log})
	if err != nil {
		return nil, err
	}
	if err = s.replay(index); err == nil {
		err = s.removeStrays(o.Log)
	}
	if err != nil {
		index.Close()
		return nil, err
	}
	s.index = index
	return s, nil
}

// Put seals data as an object of the kind, keeps it for the kind's retention, and returns its reference. It returns
// once the object's files are written and the index's line is synced to the disk. It refuses a kind the schedule
// doesn't name (ErrKind).
func (s *Store) Put(kind string, data []byte) (Ref, error) {
	s.lock.Lock()
	defer s.lock.Unlock()
	if s.index == nil {
		return "", ErrClosed
	}
	k, found := s.kinds[kind]
	if !found {
		return "", ErrKind
	}
	ref := newRef()
	now := s.now()
	at, until := time.Unix(now.Unix(), 0).UTC(), roundUp(now.Add(k.Retention))
	var sum string
	var err error
	switch k.Class {
	case Online:
		sum, err = s.putOnline(ref, kind, data)
	case Offline:
		sum, err = s.putOffline(ref, kind, at, data)
	}
	if err != nil {
		return "", err
	}
	l := line{Op: opPut, Ref: ref, At: at.Unix(), Kind: kind, Class: k.Class, Until: until.Unix(), Sum: sum}
	if err := s.appendLine(l); err != nil {
		s.remove(ref)
		return "", err
	}
	s.held[ref] = &object{kind: kind, class: k.Class, at: at, until: until, sum: sum}
	return ref, nil
}

// putOnline writes an Online object's files, its bytes sealed under a new data key and that key wrapped by the
// master key, and returns the sum of its sealed bytes. What it wrote is removed when it fails.
func (s *Store) putOnline(ref Ref, kind string, data []byte) (string, error) {
	dataKey := randomBytes(32)
	defer clear(dataKey)
	sealer, err := newAEAD(dataKey)
	if err != nil {
		return "", err
	}
	sealedBytes := seal(sealer, data, objectData(ref, kind))
	err = writeWhole(s.objects, string(ref), sealedBytes)
	if err == nil {
		err = writeWhole(s.keys, string(ref), seal(s.master, dataKey, keyData(ref)))
	}
	if err != nil {
		s.remove(ref)
		return "", err
	}
	return sumOf(sealedBytes), nil
}

// putOffline writes an Offline object's file, its bytes sealed to the evidence key, and returns the sum of its sealed
// bytes. What it wrote is removed when it fails.
func (s *Store) putOffline(ref Ref, kind string, at time.Time, data []byte) (string, error) {
	sealedBytes, err := sealRecord(s.evidence, Record{Ref: ref, Kind: kind, At: at}, data)
	if err == nil {
		err = writeWhole(s.objects, string(ref), sealedBytes)
	}
	if err != nil {
		s.remove(ref)
		return "", err
	}
	return sumOf(sealedBytes), nil
}

// remove removes an object's files: its data key first, so its sealed bytes open no more from then on.
func (s *Store) remove(ref Ref) error {
	err := removeFile(s.keys, string(ref))
	if err == nil {
		err = syncDir(s.keys)
	}
	if err == nil {
		err = removeFile(s.objects, string(ref))
	}
	return err
}

// Get opens the Online object ref references and returns its bytes. It journals the read, by whom and why, before it
// opens the object, so every read is on record and nothing is opened that isn't. It refuses a reference to no object
// (ErrNotFound), to a shredded one (ErrShredded) or to an Offline one, which the store can't open (ErrClass), and
// gives no bytes for an object whose files don't open (ErrAuthentication).
func (s *Store) Get(ref Ref, by Actor, reason string) ([]byte, error) {
	s.lock.Lock()
	defer s.lock.Unlock()
	o, err := s.read(ref, Online, by, reason)
	if err != nil {
		return nil, err
	}
	if s.master == nil {
		return nil, ErrKey
	}
	sealedBytes, err := s.sealedBytes(ref, o)
	if err != nil {
		return nil, err
	}
	wrapped, err := os.ReadFile(filepath.Join(s.keys, string(ref)))
	if err != nil {
		return nil, err
	}
	dataKey, err := open(s.master, wrapped, keyData(ref))
	defer clear(dataKey)
	if err != nil {
		return nil, err
	}
	opener, err := newAEAD(dataKey)
	if err != nil {
		return nil, ErrAuthentication
	}
	return open(opener, sealedBytes, objectData(ref, o.kind))
}

// Record gives out the Offline object ref references, sealed as the store keeps it, for the holder of the evidence
// key's private half to open with OpenRecord. It journals the read, by whom and why, before it reads the object. It
// refuses a reference to no object (ErrNotFound), to a shredded one (ErrShredded) or to an Online one (ErrClass).
func (s *Store) Record(ref Ref, by Actor, reason string) (Record, error) {
	s.lock.Lock()
	defer s.lock.Unlock()
	o, err := s.read(ref, Offline, by, reason)
	if err != nil {
		return Record{}, err
	}
	sealedBytes, err := s.sealedBytes(ref, o)
	if err != nil {
		return Record{}, err
	}
	return Record{Ref: ref, Kind: o.kind, At: o.at, Sealed: sealedBytes}, nil
}

// sealedBytes are the sealed bytes of the object ref references, when they're the bytes its put line's sum is of:
// otherwise ErrAuthentication, and none.
func (s *Store) sealedBytes(ref Ref, o *object) ([]byte, error) {
	sealedBytes, err := os.ReadFile(filepath.Join(s.objects, string(ref)))
	if err != nil {
		return nil, err
	}
	if sumOf(sealedBytes) != o.sum {
		return nil, ErrAuthentication
	}
	return sealedBytes, nil
}

// read is the object of the class ref references, while it's kept, once the index has journaled its read, by whom
// and why. The caller holds the lock.
func (s *Store) read(ref Ref, class Class, by Actor, reason string) (*object, error) {
	o, err := s.live(ref)
	if err != nil {
		return nil, err
	}
	if o.class != class {
		return nil, ErrClass
	}
	if err := s.appendLine(line{Op: opRead, Ref: ref, At: s.now().Unix(), By: by, Reason: reason}); err != nil {
		return nil, err
	}
	return o, nil
}

// live is the object ref references, while it's kept. The caller holds the lock.
func (s *Store) live(ref Ref) (*object, error) {
	if s.index == nil {
		return nil, ErrClosed
	}
	o := s.held[ref]
	switch {
	case o == nil:
		return nil, ErrNotFound
	case o.shredded:
		return nil, ErrShredded
	}
	return o, nil
}

// Hold keeps the object ref references until at least until, for a legal hold, whatever its retention: an object is
// kept until the latest of its retention's end and its holds'. A hold never shortens what's kept, and isn't lifted:
// the object goes at the first sweep after its last hold ends. The index keeps the hold, by whom and why. It refuses
// a reference to no object (ErrNotFound) or to a shredded one (ErrShredded), and a hold that has already ended
// (ErrHold).
func (s *Store) Hold(ref Ref, until time.Time, by Actor, reason string) error {
	s.lock.Lock()
	defer s.lock.Unlock()
	o, err := s.live(ref)
	if err != nil {
		return err
	}
	now := s.now()
	if !until.After(now) {
		return ErrHold
	}
	until = roundUp(until)
	l := line{Op: opHold, Ref: ref, At: now.Unix(), Until: until.Unix(), By: by, Reason: reason}
	if err := s.appendLine(l); err != nil {
		return err
	}
	o.hold(until)
	return nil
}

// Sweep shreds every object whose retention and holds have ended at the store's time, and returns their references,
// in order.
// It deletes an object's files, its data key first, before the index records it, so the index never says an object
// is shredded that isn't; a sweep a crash stopped is finished by the next. On an error, it returns the references it
// shredded before it.
func (s *Store) Sweep() ([]Ref, error) {
	s.lock.Lock()
	defer s.lock.Unlock()
	if s.index == nil {
		return nil, ErrClosed
	}
	now := s.now()
	var due []Ref
	for ref, o := range s.held {
		if !o.shredded && !now.Before(o.until) {
			due = append(due, ref)
		}
	}
	slices.Sort(due)
	for index, ref := range due {
		err := s.remove(ref)
		if err == nil {
			err = s.appendLine(line{Op: opShred, Ref: ref, At: now.Unix()})
		}
		if err != nil {
			return due[:index], err
		}
		s.held[ref].shredded = true
	}
	if len(due) > 0 {
		if err := syncDir(s.objects); err != nil {
			return due, fmt.Errorf("sealed: the folder couldn't be synced after the sweep: %w", err)
		}
	}
	return due, nil
}

// Close closes the store. Every call after it returns ErrClosed.
func (s *Store) Close() error {
	s.lock.Lock()
	defer s.lock.Unlock()
	if s.index == nil {
		return ErrClosed
	}
	err := s.index.Close()
	s.index = nil
	return err
}
