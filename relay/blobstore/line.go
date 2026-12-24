package blobstore

import (
	"bytes"
	"encoding/json"
	"fmt"
	"time"

	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/journal"
)

// line is one line of an index's journal: the whole state of one blob, as the last line about it gives it. A blob
// the index keeps a record of has each of the record's fields; one deleted is Gone, with what a purge still owed for
// it needs. Times are written in UTC, and a field with no value is left out.
type line struct {
	// Hash names the blob.
	Hash string `json:"hash"`
	// Type is the blob's media type.
	Type string `json:"type,omitempty"`
	// Size is the blob's length in bytes.
	Size int64 `json:"size,omitempty"`
	// Gone says the blob was deleted: the index keeps no record of it.
	Gone bool `json:"gone,omitempty"`
	// Purge says a purge of the blob's URLs is owed.
	Purge bool `json:"purge,omitempty"`
	// Owners, Stored, LastUploaded, Safety (by its name), Label, Quarantined, NextCheck, Tries, Referenced and Holds
	// are the record's fields of those names.
	Owners       []string  `json:"owners,omitempty"`
	Stored       time.Time `json:"stored,omitzero"`
	LastUploaded time.Time `json:"lastUploaded,omitzero"`
	Safety       string    `json:"safety,omitempty"`
	Label        string    `json:"label,omitempty"`
	Quarantined  bool      `json:"quarantined,omitempty"`
	NextCheck    time.Time `json:"nextCheck,omitzero"`
	Tries        int       `json:"tries,omitempty"`
	Referenced   time.Time `json:"referenced,omitzero"`
	Holds        []string  `json:"holds,omitempty"`
}

// lineOf is the line that gives the state of the blob hash names: record, or none when it's the zero Record, and a
// purge owed for owed, or none when it's the zero BlobRef.
func lineOf(hash string, record bloblife.Record, owed contract.BlobRef) line {
	if record.Blob.Hash == "" {
		return line{Hash: hash, Type: owed.Type, Size: owed.Size, Gone: true, Purge: owed.Hash != ""}
	}
	return line{
		Hash:         hash,
		Type:         record.Blob.Type,
		Size:         record.Blob.Size,
		Purge:        owed.Hash != "",
		Owners:       record.Owners,
		Stored:       record.Stored.UTC(),
		LastUploaded: record.LastUploaded.UTC(),
		Safety:       record.Safety.String(),
		Label:        record.Label,
		Quarantined:  record.Quarantined,
		NextCheck:    record.NextCheck.UTC(),
		Tries:        record.Tries,
		Referenced:   record.Referenced.UTC(),
		Holds:        record.Holds,
	}
}

// state reads the line back: the blob's record, or the zero Record when it's gone, and the purge owed for it, or the
// zero BlobRef for none. It refuses a line that names no blob, or a safety state there's none of, with an error that
// wraps journal.ErrDamaged.
func (l line) state() (bloblife.Record, contract.BlobRef, error) {
	blob := contract.BlobRef{Hash: l.Hash, Type: l.Type, Size: l.Size}
	var owed contract.BlobRef
	if l.Purge {
		owed = blob
	}
	if checkHash(l.Hash) != nil {
		return bloblife.Record{}, contract.BlobRef{}, fmt.Errorf("blobstore: an index line naming no blob: %w",
			journal.ErrDamaged)
	}
	if l.Gone {
		return bloblife.Record{}, owed, nil
	}
	safety, known := safetyState(l.Safety)
	if !known {
		return bloblife.Record{}, contract.BlobRef{}, fmt.Errorf("blobstore: an index line with no safety state: %w",
			journal.ErrDamaged)
	}
	return bloblife.Record{
		Blob:         blob,
		Owners:       l.Owners,
		Stored:       l.Stored,
		LastUploaded: l.LastUploaded,
		Safety:       safety,
		Label:        l.Label,
		Quarantined:  l.Quarantined,
		NextCheck:    l.NextCheck,
		Tries:        l.Tries,
		Referenced:   l.Referenced,
		Holds:        l.Holds,
	}, owed, nil
}

// equal reports whether the line gives the same state as other, as the journal would write them.
func (l line) equal(other line) bool {
	a, errA := json.Marshal(l)
	b, errB := json.Marshal(other)
	return errA == nil && errB == nil && bytes.Equal(a, b)
}

// safetyState is the safety state whose name, as contract.SafetyState's String gives it, is name.
func safetyState(name string) (contract.SafetyState, bool) {
	for state := contract.SafetyPending; state <= contract.SafetyBlocked; state++ {
		if state.String() == name {
			return state, true
		}
	}
	return 0, false
}
