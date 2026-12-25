package bloblife

import (
	"fmt"
	"slices"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/contract"
)

// Upload decides on an upload of blob by uploader, a key as 64 lowercase hex digits that the request's auth proved,
// once the server has the bytes and their hash; known is the server's record of the blob, or the zero Record when it
// holds none. It returns the record the server keeps: for a new blob, one stored now with uploader its owner,
// pending, and due for its check at once when the namespace has a classifier; for a known one, known with uploader
// among its owners, uploaded again now (LastUploaded), which gives the uploader time to name it, the policy's
// OrphanAfter for a blob no live event has named yet and its UnusedAfter for one named before, and never deletes it
// sooner (Retain); the server keeps the bytes it holds and drops the copy. Either way the server answers with the
// record's Descriptor, which gives the first upload's time.
//
// It refuses, and returns no record, with BannedKey for an uploader the ban list bans now; with Banned for a hash it
// bans now, or a blob blocked on the server, which the ban list may not name yet; and with OwnersFull for a new
// uploader of a blob that has as many owners as the policy keeps. Values the server should never give are refused
// with an error that wraps ErrInput: an uploader or a hash that isn't 64 lowercase hex digits, a size below zero, no
// type, or a known record of another blob.
func (l *Lifecycle) Upload(uploader string, blob contract.BlobRef, known Record) (Record, error) {
	if err := checkUpload(uploader, blob, known); err != nil {
		return Record{}, err
	}
	now, list := l.now(), l.bans()
	if _, banned := list.Match(bans.Key, uploader, now); banned {
		return Record{}, BannedKey
	}
	if _, banned := list.Match(bans.Hash, blob.Hash, now); banned || known.Safety == contract.SafetyBlocked {
		return Record{}, Banned
	}
	if known.none() {
		return Record{Blob: blob, Owners: []string{uploader}, Stored: now, LastUploaded: now}, nil
	}
	record := known
	if !slices.Contains(known.Owners, uploader) {
		if len(known.Owners) >= l.policy.MaxOwners {
			return Record{}, OwnersFull
		}
		record.Owners = added(known.Owners, uploader)
	}
	record.LastUploaded = later(known.LastUploaded, now)
	return record, nil
}

// checkUpload refuses an upload's values the server should never give.
func checkUpload(uploader string, blob contract.BlobRef, known Record) error {
	switch {
	case (contract.Ref{Type: contract.RefKey, Value: uploader}).Validate() != nil:
		return fmt.Errorf("%w: an uploader that isn't a key", ErrInput)
	case (contract.Ref{Type: contract.RefBlob, Value: blob.Hash}).Validate() != nil:
		return fmt.Errorf("%w: a hash that isn't a SHA-256", ErrInput)
	case blob.Size < 0:
		return fmt.Errorf("%w: a size below zero", ErrInput)
	case blob.Type == "":
		return fmt.Errorf("%w: no type", ErrInput)
	case !known.none() && known.Blob.Hash != blob.Hash:
		return fmt.Errorf("%w: a known record of another blob", ErrInput)
	}
	return nil
}
