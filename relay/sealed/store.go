package sealed

import (
	"bytes"
	"crypto/aes"
	"crypto/cipher"
	"crypto/rand"
	"encoding/hex"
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
	// ErrKind is a kind the schedule doesn't name, or a schedule with a kind that isn't one: a name that isn't 1 to
	// 64 ASCII letters, digits, and - _ or ., a class that isn't Online or Offline, or a name given twice.
	ErrKind Error = "sealed: a kind the schedule doesn't name"
	// ErrKey is a key the store needs and doesn't have, or one that isn't a key: a master key, for a schedule with an
	// Online kind, that isn't 32 bytes written as 64 hex digits and a newline.
	ErrKey Error = "sealed: a key the store needs is missing or isn't a key"
	// ErrNotFound is a reference to no object the store put.
	ErrNotFound Error = "sealed: no such object"
	// ErrShredded is a reference to an object a sweep shredded.
	ErrShredded Error = "sealed: the object was shredded"
	// ErrAuthentication is an object whose files don't open: changed, or sealed under another key. No bytes come back.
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

// Options say where a store is kept, what it keeps, and what it takes from the program.
type Options struct {
	// Dir is the folder the store's files are in. It must be there already.
	Dir string
	// Kinds are the instance's schedule: each kind of material the store keeps, its class and its retention.
	Kinds []Kind
	// MasterKey wraps the data keys of Online objects: 32 bytes, its file holding them as 64 hex digits and a
	// newline. A schedule with an Online kind needs it.
	MasterKey keyfile.Key
	// Now is the time; nil means the system's clock.
	Now func() time.Time
	// Log takes a line for each thing the store recovers from; nil means none. A line gives a count, never an
	// object, a reference or a key.
	Log func(line string)
}

// Store is an evidence store, open. Several goroutines may use it at once.
type Store struct {
	kinds   map[string]Kind
	master  cipher.AEAD // nil without a master key
	now     func() time.Time
	objects string // the folder of sealed bytes
	keys    string // the folder of wrapped data keys

	lock  sync.Mutex
	index *journal.Journal[line] // nil once closed
	held  map[Ref]*object
}

// object is what the index says of an object.
type object struct {
	kind     string
	class    Class
	until    time.Time // when its retention ends
	shredded bool
}

// The index's operations.
const (
	opPut   = "put"
	opRead  = "read"
	opShred = "shred"
)

// line is one line of the index.
type line struct {
	Op     string `json:"op"`
	Ref    Ref    `json:"ref"`
	At     int64  `json:"at"`
	Kind   string `json:"kind,omitempty"`
	Class  Class  `json:"class,omitempty"`
	Until  int64  `json:"until,omitempty"`
	By     Actor  `json:"by,omitempty"`
	Reason string `json:"reason,omitempty"`
}

// Open opens the store o describes, making a new one when its folder holds none. It removes every file the index
// doesn't name, such as one a crash in the middle of Put left. It refuses a schedule with a kind that isn't one
// (ErrKind), a master key a schedule needs and doesn't have (ErrKey), and an index that's damaged (ErrDamaged).
func Open(o Options) (*Store, error) {
	kinds := map[string]Kind{}
	for _, k := range o.Kinds {
		if _, twice := kinds[k.Name]; twice || !isName(k.Name, 64) || k.Class != Online {
			return nil, ErrKind
		}
		kinds[k.Name] = k
	}
	s := &Store{kinds: kinds, now: o.Now, held: map[Ref]*object{}}
	if s.now == nil {
		s.now = time.Now
	}
	master, err := aeadFor(o.MasterKey)
	if err != nil {
		return nil, err
	}
	if master == nil && len(kinds) > 0 {
		return nil, ErrKey
	}
	s.master = master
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
	number := 1
	err = index.Replay(func(l line) error {
		number++
		if !s.apply(l) {
			return fmt.Errorf("sealed: index line %d: %w", number, ErrDamaged)
		}
		return nil
	})
	if err == nil {
		err = s.removeStrays(o.Log)
	}
	if err != nil {
		index.Close()
		return nil, err
	}
	s.index = index
	return s, nil
}

// aeadFor is AES-256-GCM under the key, which its file holds as 64 hex digits and a newline; nil for the zero Key.
func aeadFor(key keyfile.Key) (cipher.AEAD, error) {
	held := key.Bytes()
	defer clear(held)
	if held == nil {
		return nil, nil
	}
	digits := bytes.TrimSuffix(held, []byte("\n"))
	raw := make([]byte, 32)
	defer clear(raw)
	if n, err := hex.Decode(raw, digits); err != nil || n != 32 || len(digits) != 64 {
		return nil, ErrKey
	}
	return newAEAD(raw)
}

// newAEAD is AES-256-GCM under a 32-byte key.
func newAEAD(key []byte) (cipher.AEAD, error) {
	block, err := aes.NewCipher(key)
	if err != nil {
		return nil, err
	}
	return cipher.NewGCM(block)
}

// apply brings the index's state up to l, and reports whether l follows from the lines before it.
func (s *Store) apply(l line) bool {
	if !isRef(l.Ref) {
		return false
	}
	o := s.held[l.Ref]
	switch {
	case l.Op == opPut && o == nil && isName(l.Kind, 64) && l.Class == Online:
		s.held[l.Ref] = &object{kind: l.Kind, class: l.Class, until: time.Unix(l.Until, 0).UTC()}
	case l.Op == opRead && o != nil && !o.shredded:
	case l.Op == opShred && o != nil && !o.shredded:
		o.shredded = true
	default:
		return false
	}
	return true
}

// removeStrays removes every file in the store's folders that isn't a live object's, such as one a crash in the
// middle of Put left, and logs how many it removed.
func (s *Store) removeStrays(log func(string)) error {
	removed := 0
	for _, folder := range []string{s.keys, s.objects} {
		entries, err := os.ReadDir(folder)
		if err != nil {
			return err
		}
		before := removed
		for _, entry := range entries {
			if o := s.held[Ref(entry.Name())]; o != nil && !o.shredded {
				continue
			}
			if err := os.RemoveAll(filepath.Join(folder, entry.Name())); err != nil {
				return err
			}
			removed++
		}
		if removed > before {
			if err := syncDir(folder); err != nil {
				return err
			}
		}
	}
	if removed > 0 && log != nil {
		log(fmt.Sprintf("sealed: removed %d files the index doesn't name, which a crash left", removed))
	}
	return nil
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
	at := s.now()
	until := roundUp(at.Add(k.Retention))
	dataKey := randomBytes(32)
	defer clear(dataKey)
	sealer, err := newAEAD(dataKey)
	if err != nil {
		return "", err
	}
	sealedBytes := seal(sealer, data, objectData(ref, kind))
	wrapped := seal(s.master, dataKey, keyData(ref))
	if err := s.write(ref, sealedBytes, wrapped); err != nil {
		return "", err
	}
	l := line{Op: opPut, Ref: ref, At: at.Unix(), Kind: kind, Class: k.Class, Until: until.Unix()}
	if err := s.index.Append(l); err != nil {
		s.remove(ref)
		return "", err
	}
	s.held[ref] = &object{kind: kind, class: k.Class, until: until}
	return ref, nil
}

// write writes an object's files: its sealed bytes, and its wrapped data key. What it wrote is removed when it fails.
func (s *Store) write(ref Ref, sealedBytes, wrapped []byte) error {
	err := writeWhole(s.objects, string(ref), sealedBytes)
	if err == nil {
		err = writeWhole(s.keys, string(ref), wrapped)
	}
	if err != nil {
		s.remove(ref)
	}
	return err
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

// Get opens the object ref references and returns its bytes. It journals the read, by whom and why, before it opens
// the object, so every read is on record and nothing is opened that isn't. It refuses a reference to no object
// (ErrNotFound) or to a shredded one (ErrShredded), and gives no bytes for an object whose files don't open
// (ErrAuthentication).
func (s *Store) Get(ref Ref, by Actor, reason string) ([]byte, error) {
	s.lock.Lock()
	defer s.lock.Unlock()
	o, err := s.live(ref)
	if err != nil {
		return nil, err
	}
	if s.master == nil {
		return nil, ErrKey
	}
	if err := s.index.Append(line{Op: opRead, Ref: ref, At: s.now().Unix(), By: by, Reason: reason}); err != nil {
		return nil, err
	}
	sealedBytes, err := os.ReadFile(filepath.Join(s.objects, string(ref)))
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

// Sweep shreds every object whose retention has ended at the store's time, and returns their references, in order.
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
			err = s.index.Append(line{Op: opShred, Ref: ref, At: now.Unix()})
		}
		if err != nil {
			return due[:index], err
		}
		s.held[ref].shredded = true
	}
	if len(due) > 0 {
		if err := syncDir(s.objects); err != nil {
			return due, err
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

// seal seals plaintext with aead under a random nonce, bound to data: the nonce, then the sealed bytes.
func seal(aead cipher.AEAD, plaintext, data []byte) []byte {
	nonce := randomBytes(aead.NonceSize())
	return aead.Seal(nonce, nonce, plaintext, data)
}

// open opens what seal sealed with aead, bound to data, or returns ErrAuthentication and no bytes.
func open(aead cipher.AEAD, sealedBytes, data []byte) ([]byte, error) {
	size := aead.NonceSize()
	if len(sealedBytes) < size {
		return nil, ErrAuthentication
	}
	plaintext, err := aead.Open(nil, sealedBytes[:size], sealedBytes[size:], data)
	if err != nil {
		return nil, ErrAuthentication
	}
	return plaintext, nil
}

// objectData is what an online object's sealed bytes are bound to: its reference and kind, so they open as no other
// object's.
func objectData(ref Ref, kind string) []byte {
	return []byte("sealed object\x00" + string(ref) + "\x00" + kind)
}

// keyData is what an online object's wrapped data key is bound to: its reference, so it unwraps as no other's.
func keyData(ref Ref) []byte {
	return []byte("sealed data key\x00" + string(ref))
}

// newRef is a new object's reference: 16 random bytes as 32 lowercase hex digits.
func newRef() Ref {
	return Ref(hex.EncodeToString(randomBytes(16)))
}

// randomBytes is n random bytes from the system's secure source.
func randomBytes(n int) []byte {
	b := make([]byte, n)
	rand.Read(b)
	return b
}

// roundUp is t, rounded up to a whole second, as the index keeps it, so a retention never ends early.
func roundUp(t time.Time) time.Time {
	whole := t.Truncate(time.Second)
	if whole.Before(t) {
		whole = whole.Add(time.Second)
	}
	return whole.UTC()
}

// isRef reports whether r is a reference the store makes: 32 lowercase hex digits.
func isRef(r Ref) bool {
	if len(r) != 32 {
		return false
	}
	for _, c := range []byte(r) {
		if (c < '0' || c > '9') && (c < 'a' || c > 'f') {
			return false
		}
	}
	return true
}

// isName reports whether text is 1 to most ASCII letters, digits, and - _ or ., so it names a kind and can carry
// nothing else.
func isName(text string, most int) bool {
	if len(text) == 0 || len(text) > most {
		return false
	}
	for _, c := range []byte(text) {
		isLetter := c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z'
		if !isLetter && (c < '0' || c > '9') && c != '-' && c != '_' && c != '.' {
			return false
		}
	}
	return true
}
