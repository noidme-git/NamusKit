// Package spool keeps ticket drafts (contract.TicketDraft) in a folder until the moderation worker takes them: the
// services that find something for a moderator, such as the write policy and the blob server, put drafts in, and
// the worker lists them, reads each into a case, and acknowledges it, which removes it.
//
// Each draft is one file, named by the SHA-256 of its JSON, so putting the same draft again keeps one copy, and a
// worker that dies before it acknowledges a draft finds it again. A draft is written whole or not at all: Put writes
// it to a temporary file, syncs it to the disk, renames it into place and syncs the folder, so a writer that dies
// mid-file leaves a temporary file that List passes over, never half a draft under a draft's name. List reports a
// file under a draft's name that isn't a whole draft (one that doesn't match its name's hash, or that
// contract.ParseTicketDraft refuses) and leaves it for the operator, so no reader takes it for a draft.
//
// The folder belongs to the relay's services: Open refuses one that others may write to, and its files are the
// owner's alone (mode 0600). Every file is opened inside it, so no name, link or folder in it leads outside. A
// spool is a short queue, which the worker drains as it fills: List reads every draft in it.
//
// Level: organism.
package spool

import (
	"cmp"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"io"
	"io/fs"
	"os"
	"slices"
	"strconv"
	"strings"
	"sync/atomic"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// The problems a spool finds.
const (
	// OpenFolder is a folder that others than its owner may write to, which Open refuses.
	OpenFolder strict.Problem = "a folder others than its owner may write to"
	// BadName is a draft's name that isn't one: 64 lowercase hex digits.
	BadName strict.Problem = "not a draft's name: 64 lowercase hex digits"
	// NotItsHash is a file under a draft's name whose bytes aren't that name's hash: a draft some writer or disk
	// left torn.
	NotItsHash strict.Problem = "a file whose bytes aren't its name's hash"
)

// The parts of the spool's files' names.
const (
	// draftSuffix ends a draft's file name, after its name.
	draftSuffix = ".json"
	// tempPrefix starts a temporary file's name: a hidden file, which List passes over.
	tempPrefix = ".tmp-"
)

// Spool is a folder of ticket drafts. Several goroutines may use it at once, and several processes may use one
// folder, each with a Spool of its own.
type Spool struct {
	root   *os.Root
	create func(name string) (tempFile, error) // makes a temporary file in the folder
	count  atomic.Uint64                       // the temporary files this spool has made
}

// tempFile is a temporary file Put writes a draft to.
type tempFile interface {
	io.Writer
	Sync() error
	Close() error
}

// Entry is one file a spool lists under a draft's name: the draft, or why the file isn't one.
type Entry struct {
	// Name is the draft's name: the SHA-256 of its JSON, as 64 lowercase hex digits, which Ack takes.
	Name string
	// Draft is the draft the file holds; the zero draft when Err isn't nil.
	Draft contract.TicketDraft
	// Err is why the file isn't a whole draft this reader takes: NotItsHash, or contract.ParseTicketDraft's refusal,
	// as when a later version of a writer wrote it. Such a file stays until the operator moves it.
	Err error
}

// Open opens the spool in the folder dir, and makes the folder, and any it's in, with mode 0700 when there's none.
// It refuses with OpenFolder a folder that others than its owner may write to. Close the spool when done.
func Open(dir string) (*Spool, error) {
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return nil, err
	}
	root, err := os.OpenRoot(dir)
	if err != nil {
		return nil, err
	}
	info, err := root.Stat(".")
	if err == nil && info.Mode().Perm()&0o022 != 0 {
		err = OpenFolder
	}
	if err != nil {
		_ = root.Close()
		return nil, err
	}
	s := &Spool{root: root}
	s.create = func(name string) (tempFile, error) {
		file, err := root.OpenFile(name, os.O_WRONLY|os.O_CREATE|os.O_TRUNC, 0o600)
		if err != nil {
			return nil, err
		}
		return file, nil
	}
	return s, nil
}

// Close closes the spool's folder.
func (s *Spool) Close() error {
	return s.root.Close()
}

// Put writes draft into the spool, whole, and returns its name: the SHA-256 of its JSON, as MarshalJSON writes it,
// so the same draft always has the same name, and putting it again keeps one copy. It returns the draft's refusals,
// and writes nothing, for a draft Validate refuses; and an error, leaving no file of its own behind, when it can't
// write it. When it can't sync the folder after the rename, it returns the name with the error: the draft is in
// place but may not outlast a crash, and putting it again is safe.
func (s *Spool) Put(draft contract.TicketDraft) (string, error) {
	data, err := draft.MarshalJSON()
	if err != nil {
		return "", err
	}
	sum := sha256.Sum256(data)
	name := hex.EncodeToString(sum[:])
	temp := tempPrefix + name + "-" + strconv.Itoa(os.Getpid()) + "-" + strconv.FormatUint(s.count.Add(1), 10)
	if err := s.writeTemp(temp, data); err != nil {
		_ = s.root.Remove(temp)
		return "", err
	}
	if err := s.root.Rename(temp, name+draftSuffix); err != nil {
		_ = s.root.Remove(temp)
		return "", err
	}
	return name, s.syncFolder()
}

// writeTemp writes data to a new temporary file and syncs it to the disk.
func (s *Spool) writeTemp(temp string, data []byte) error {
	file, err := s.create(temp)
	if err != nil {
		return err
	}
	_, err = file.Write(data)
	if err == nil {
		err = file.Sync()
	}
	return errors.Join(err, file.Close())
}

// syncFolder syncs the folder to the disk, so a rename into it lasts.
func (s *Spool) syncFolder() error {
	folder, err := s.root.Open(".")
	if err != nil {
		return err
	}
	return errors.Join(folder.Sync(), folder.Close())
}

// List returns every file in the spool under a draft's name, the oldest draft first, by its At, and then by name,
// with a file that isn't a whole draft first of all. It passes over every other file: temporary files, a writer's
// that died mid-file among them, and folders.
func (s *Spool) List() ([]Entry, error) {
	folder, err := s.root.Open(".")
	if err != nil {
		return nil, err
	}
	files, err := folder.ReadDir(-1)
	_ = folder.Close()
	if err != nil {
		return nil, err
	}
	var entries []Entry
	for _, file := range files {
		name, isDraft := strings.CutSuffix(file.Name(), draftSuffix)
		if !isDraft || !file.Type().IsRegular() || !isName(name) {
			continue
		}
		entry, err := s.read(name)
		if errors.Is(err, fs.ErrNotExist) {
			continue // acknowledged since the folder was read
		}
		if err != nil {
			return nil, err
		}
		entries = append(entries, entry)
	}
	slices.SortFunc(entries, func(a, b Entry) int {
		return cmp.Or(a.Draft.At.Compare(b.Draft.At), strings.Compare(a.Name, b.Name))
	})
	return entries, nil
}

// read reads the draft named name: up to one byte more than a draft may hold, so it never reads a long file whole.
// It returns an error only when it can't read the file.
func (s *Spool) read(name string) (Entry, error) {
	file, err := s.root.Open(name + draftSuffix)
	if err != nil {
		return Entry{}, err
	}
	data, err := io.ReadAll(io.LimitReader(file, contract.MaxDraftBytes+1))
	_ = file.Close()
	if err != nil {
		return Entry{}, err
	}
	entry := Entry{Name: name}
	sum := sha256.Sum256(data)
	if len(data) <= contract.MaxDraftBytes && hex.EncodeToString(sum[:]) != name {
		entry.Err = NotItsHash
		return entry, nil
	}
	draft, err := contract.ParseTicketDraft(data)
	if err != nil {
		entry.Err = err
		return entry, nil
	}
	entry.Draft = draft
	return entry, nil
}

// Ack acknowledges the draft named name, which removes it from the spool. Acknowledging a draft the spool doesn't
// hold, as one acknowledged before, is no error. It refuses a name that isn't a draft's with BadName.
func (s *Spool) Ack(name string) error {
	if !isName(name) {
		return BadName
	}
	if err := s.root.Remove(name + draftSuffix); err != nil && !errors.Is(err, fs.ErrNotExist) {
		return err
	}
	return nil
}

// isName reports whether name is a draft's name: a SHA-256 as 64 lowercase hex digits, written as a blob's hash is.
func isName(name string) bool {
	return contract.Ref{Type: contract.RefBlob, Value: name}.Validate() == nil
}
