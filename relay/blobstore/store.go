package blobstore

import (
	"io"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// Store keeps blobs' bytes, each under its hash: the SHA-256 of its bytes, as 64 lowercase hex digits. It names a
// blob by nothing else, so a hash it's given is the only name a request can lead it to, and it refuses one that isn't
// 64 lowercase hex digits with nostr.NotLowercaseHex before it touches anything. A blob is written whole or not at
// all: no reader sees one until its upload is committed, and a writer that dies first leaves none. Several goroutines
// may use a store at once.
//
// Disk is the store on a mounted volume; another kind, such as object storage, is an adapter of its own, and
// blobstoretest.Contract checks each against the same rules.
type Store interface {
	// Create begins a new blob: an Upload the server writes the bytes to, which no reader sees until it's committed.
	Create() (Upload, error)
	// Open opens the blob whose hash is hash, to read from its start or any place in it, as a ranged request asks.
	// It returns an error that is fs.ErrNotExist for a blob the store doesn't hold.
	Open(hash string) (io.ReadSeekCloser, error)
	// Remove deletes the blob whose hash is hash. Removing a blob the store doesn't hold, or removed before, is no
	// error, so a caller that failed may remove it again.
	Remove(hash string) error
}

// Upload is a blob being written to a store, which one goroutine writes. It holds the bytes apart until Commit puts
// them in place under their hash, or Discard drops them, and either ends it.
type Upload interface {
	// Write adds bytes at the blob's end.
	io.Writer
	// ReadAt reads the bytes written so far, so the server checks the blob before it commits it.
	io.ReaderAt
	// Commit puts the bytes written in place under hash, which must be their SHA-256, as the server's hash of the
	// upload gives it: it refuses bytes whose hash is another with NotItsHash, and keeps the upload, for Discard.
	// It returns once the blob outlasts a crash. When it fails after the blob is in place, the blob reads whole, and
	// committing the same bytes again is safe. A blob the store holds already stays as it is.
	Commit(hash string) error
	// Discard drops the bytes written, unless Commit put them in place. Discarding an upload that ended already is
	// no error, so a server discards each upload once it's done with it, whatever became of it.
	Discard() error
}

// The problems a store finds.
const (
	// NotItsHash is bytes whose SHA-256 isn't the hash they're to be kept under.
	NotItsHash strict.Problem = "bytes whose SHA-256 isn't the hash given"
	// OpenFolder is a folder that others than its owner may write to, which OpenDisk refuses: another user could put
	// a file in it under a blob's hash that isn't the blob.
	OpenFolder strict.Problem = "a folder others than its owner may write to"
)

// checkHash returns nostr.NotLowercaseHex for a hash that isn't a blob's: 64 lowercase hex digits. contract.Ref owns
// that rule; this asks it.
func checkHash(hash string) error {
	return contract.Ref{Type: contract.RefBlob, Value: hash}.Validate()
}
