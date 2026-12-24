// Package blobstoretest is test support for the packages that keep blobs: Store, a blobstore.Store in memory that a
// server's tests use in place of a disk, and Contract, the rules every blobstore.Store keeps, which Store, Disk and any
// later kind of store each pass. Only tests and other test support import it, which the layout tests check.
//
// Level: organism.
// Test support.
package blobstoretest

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"io"
	"io/fs"
	"sync"

	"github.com/noidme-git/NamusKit/relay/blobstore"
	"github.com/noidme-git/NamusKit/relay/contract"
)

// Store is a blobstore.Store that keeps its blobs in memory. Its zero value holds none and is ready to use; several
// goroutines may use it at once.
type Store struct {
	lock  sync.Mutex
	blobs map[string][]byte
}

// Create begins a new blob, as blobstore.Store says.
func (s *Store) Create() (blobstore.Upload, error) {
	return &upload{store: s}, nil
}

// Open opens the blob whose hash is hash, as blobstore.Store says: a copy of its bytes.
func (s *Store) Open(hash string) (io.ReadSeekCloser, error) {
	if err := checkHash(hash); err != nil {
		return nil, err
	}
	s.lock.Lock()
	defer s.lock.Unlock()
	data, held := s.blobs[hash]
	if !held {
		return nil, &fs.PathError{Op: "open", Path: hash, Err: fs.ErrNotExist}
	}
	return reader{bytes.NewReader(bytes.Clone(data))}, nil
}

// Remove deletes the blob whose hash is hash, as blobstore.Store says.
func (s *Store) Remove(hash string) error {
	if err := checkHash(hash); err != nil {
		return err
	}
	s.lock.Lock()
	defer s.lock.Unlock()
	delete(s.blobs, hash)
	return nil
}

// upload is an upload to a Store: the bytes written so far.
type upload struct {
	store *Store
	data  []byte
	ended bool
}

func (u *upload) Write(data []byte) (int, error) {
	if u.ended {
		return 0, fs.ErrClosed
	}
	u.data = append(u.data, data...)
	return len(data), nil
}

func (u *upload) ReadAt(data []byte, offset int64) (int, error) {
	if u.ended {
		return 0, fs.ErrClosed
	}
	return bytes.NewReader(u.data).ReadAt(data, offset)
}

func (u *upload) Commit(hash string) error {
	if err := checkHash(hash); err != nil {
		return err
	}
	if u.ended {
		return fs.ErrClosed
	}
	if sum := sha256.Sum256(u.data); hex.EncodeToString(sum[:]) != hash {
		return blobstore.NotItsHash
	}
	u.ended = true
	u.store.lock.Lock()
	defer u.store.lock.Unlock()
	if u.store.blobs == nil {
		u.store.blobs = map[string][]byte{}
	}
	if _, held := u.store.blobs[hash]; !held {
		u.store.blobs[hash] = u.data
	}
	return nil
}

func (u *upload) Discard() error {
	u.ended, u.data = true, nil
	return nil
}

// reader reads a copy of a blob's bytes.
type reader struct {
	*bytes.Reader
}

// Close does nothing: the copy goes with the reader.
func (reader) Close() error {
	return nil
}

// checkHash returns nostr.NotLowercaseHex for a hash that isn't a blob's, as contract.Ref says.
func checkHash(hash string) error {
	return contract.Ref{Type: contract.RefBlob, Value: hash}.Validate()
}
