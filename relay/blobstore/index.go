package blobstore

import (
	"errors"
	"fmt"
	"iter"
	"maps"
	"slices"
	"sync"

	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// NotItsRecord is a decision that returns a record for another blob than the one it was asked about, or no record
// for a blob the index holds without deleting it.
const NotItsRecord strict.Problem = "a record that isn't the blob's"

// compactAfter is the fewest lines a journal holds past what its index keeps before the index compacts it: a
// journal grows to at most twice the size of what it holds, or this many lines more.
const compactAfter = 1024

// Decision decides on one blob, as a bloblife.Lifecycle does: it takes the blob's record as the index holds it, the
// zero Record for a blob it holds none of, and returns the record to keep and the Effects the server carries out. It
// runs while the index holds the blob, so it must not call the index; it may write to the store, as a new blob's
// upload is committed in the decision that keeps its first record, and nowhere else, as Update removes the bytes of a
// blob it ends with no record of.
type Decision func(bloblife.Record) (bloblife.Record, bloblife.Effects, error)

// Index keeps the record of each blob a store holds (bloblife.Record), and the purges the server still owes the
// caches in front of it, in a journal (package journal), so they outlast a restart and a crash. Each decision on a
// blob runs while the index holds it, so it reads the record the decision before it kept, as bloblife says a server
// must; and what it returns is kept before Update returns: its record, or, when its Effects delete the blob, the
// blob's bytes removed from the store and then its record, so a crash between the two leaves a record the next
// decision deletes again, never bytes no record names. When the Effects ask for a purge, the index owes one for the
// blob, by its hash, type and size, until the server says it's done (Purged), however often it restarts.
//
// It keeps the blobs each key owns beside their records, so it gives a key's records (Owned) at the cost of that
// key's blobs, however many the index holds. It compacts its journal as it grows, to the records it holds. Several
// goroutines may use an index at once, and each decision waits for the one before it.
//
// Bound: what it keeps in memory, a record or a purge owed for each blob, and each of a record's owners, at most
// bloblife.MostOwners a blob, grows with the blobs a server stores (Blobs), which the server caps with its quota
// (quota.Config's MaxStoredBlobs), as TestTheIndexCountsItsBlobsAndThePurgesItOwes shows; it keeps a key only while a
// record names it, as TestTheIndexKeepsAKeyOnlyWhileARecordNamesIt shows.
type Index struct {
	store Store
	log   func(line string)

	lock    sync.Mutex
	journal *journal.Journal[line]
	records map[string]bloblife.Record
	owned   map[string]map[string]bool  // the hashes of the blobs each key owns, by the key, as records gives them
	bytes   int64                       // the size of the blobs records holds, as their records give it
	owed    map[string]contract.BlobRef // the blobs a purge is owed for, by hash
	lines   int                         // the journal's lines since it was last compacted
	closed  bool
}

// OpenIndex opens the index of store's blobs that the journal options name, replaying it, or makes a new one when
// there's none. It returns the journal's errors, and one that wraps journal.ErrDamaged for a line that isn't a
// blob's.
func OpenIndex(store Store, options journal.Options) (*Index, error) {
	kept, err := journal.Open[line](options)
	if err != nil {
		return nil, err
	}
	x := &Index{store: store, log: options.Log, journal: kept, records: map[string]bloblife.Record{},
		owned: map[string]map[string]bool{}, owed: map[string]contract.BlobRef{}}
	err = kept.Replay(func(l line) error {
		x.lines++
		return x.replay(l)
	})
	if err == nil && x.isBloated() {
		err = x.compact()
	}
	if err != nil {
		_ = kept.Close()
		return nil, err
	}
	return x, nil
}

// replay applies a line of the journal.
func (x *Index) replay(l line) error {
	record, owed, err := l.state()
	if err != nil {
		return err
	}
	x.set(l.Hash, record, owed)
	return nil
}

// set keeps record, or none when it's the zero Record, and the purge owed, or none when it's the zero BlobRef, for
// the blob hash names, and the blob among those of each key record names, and of no other.
func (x *Index) set(hash string, record bloblife.Record, owed contract.BlobRef) {
	before := x.records[hash]
	x.bytes -= before.Blob.Size
	for _, owner := range before.Owners {
		delete(x.owned[owner], hash)
		if len(x.owned[owner]) == 0 {
			delete(x.owned, owner)
		}
	}
	if record.Blob.Hash == "" {
		delete(x.records, hash)
	} else {
		x.records[hash] = clone(record)
		x.bytes += record.Blob.Size
		for _, owner := range record.Owners {
			if x.owned[owner] == nil {
				x.owned[owner] = map[string]bool{}
			}
			x.owned[owner][hash] = true
		}
	}
	if owed.Hash == "" {
		delete(x.owed, hash)
	} else {
		x.owed[hash] = owed
	}
}

// Record returns the record of the blob hash names, or the zero Record for one the index holds none of.
func (x *Index) Record(hash string) bloblife.Record {
	x.lock.Lock()
	defer x.lock.Unlock()
	return clone(x.records[hash])
}

// Records gives the records the index holds as Records is called, in the order of their hashes.
func (x *Index) Records() iter.Seq[bloblife.Record] {
	x.lock.Lock()
	records := make([]bloblife.Record, 0, len(x.records))
	for _, hash := range slices.Sorted(maps.Keys(x.records)) {
		records = append(records, clone(x.records[hash]))
	}
	x.lock.Unlock()
	return slices.Values(records)
}

// Owned gives the records of the blobs owner owns as Owned is called, in the order of their hashes. It reads only
// those records, so it costs what owner's blobs do, however many others the index holds.
func (x *Index) Owned(owner string) iter.Seq[bloblife.Record] {
	x.lock.Lock()
	hashes := slices.Sorted(maps.Keys(x.owned[owner]))
	records := make([]bloblife.Record, 0, len(hashes))
	for _, hash := range hashes {
		records = append(records, clone(x.records[hash]))
	}
	x.lock.Unlock()
	return slices.Values(records)
}

// Bytes is the size of the blobs the index holds a record of, as their records give it: what a quota counts as
// stored. It's kept as each record changes, so reading it costs nothing.
func (x *Index) Bytes() int64 {
	x.lock.Lock()
	defer x.lock.Unlock()
	return x.bytes
}

// Blobs is how many blobs the index keeps anything of: a record, or a purge owed for a blob it no longer holds. It's
// what a quota counts as the blobs stored (quota.Stored), so a cap on them bounds what the index keeps in memory.
func (x *Index) Blobs() int {
	x.lock.Lock()
	defer x.lock.Unlock()
	blobs := len(x.records)
	for hash := range x.owed {
		if _, held := x.records[hash]; !held {
			blobs++
		}
	}
	return blobs
}

// Update runs decide on the blob hash names, while it holds the index, and keeps what it returns, as Index says: the
// record, or, when the Effects give a Removal, the blob's bytes removed and then its record; and a purge owed when
// they ask for one. It returns what decide returned, and the zero Record once the blob is deleted.
//
// It refuses a hash that isn't 64 lowercase hex digits with nostr.NotLowercaseHex, before decide runs, and a decision
// that returns a record of another blob, or none for a blob it holds without a Removal, with NotItsRecord. On decide's
// error, or a store or a journal that fails, it returns the error and the index keeps what it had.
//
// For a blob it held no record of, an Update that keeps none, because decide failed or gave none, the decision was
// refused, or the journal couldn't keep the record, removes from the store any bytes held under hash, such as those a
// new blob's decision committed: no record names them, so no sweep would ever find them.
func (x *Index) Update(hash string, decide Decision) (bloblife.Record, bloblife.Effects, error) {
	if err := checkHash(hash); err != nil {
		return bloblife.Record{}, bloblife.Effects{}, err
	}
	x.lock.Lock()
	defer x.lock.Unlock()
	if x.closed {
		return bloblife.Record{}, bloblife.Effects{}, journal.ErrClosed
	}
	before := clone(x.records[hash])
	record, effects, err := decide(clone(before))
	if err == nil {
		record, err = x.carryOut(hash, before, record, effects, x.append)
	}
	if before.Blob.Hash == "" && (err != nil || record.Blob.Hash == "") {
		err = errors.Join(err, x.store.Remove(hash))
	}
	if err != nil {
		return before, bloblife.Effects{}, err
	}
	if x.isBloated() {
		if err := x.compact(); err != nil {
			x.logf("blobstore: the index's journal couldn't be compacted, and is compacted again later: %v", err)
		}
	}
	return record, effects, nil
}

// UpdateEach runs decide on each blob the index holds, one at a time, in the order of their hashes, while it holds
// the index, and keeps what each returns, as Update does; then it writes every change in one step, as it compacts
// its journal, so a pass that changes every record, as a sweep does, syncs the disk once rather than once a record. A
// decision that fails, or whose blob the store can't remove, leaves that blob as it was, and the pass goes on; it
// returns their errors, joined, and the compaction's. Until the compaction is written, a crash loses the pass's
// changes, but for the bytes it removed, whose records the next pass deletes again.
func (x *Index) UpdateEach(decide Decision) error {
	x.lock.Lock()
	defer x.lock.Unlock()
	if x.closed {
		return journal.ErrClosed
	}
	var errs []error
	changed := false
	for _, hash := range slices.Sorted(maps.Keys(x.records)) {
		before := clone(x.records[hash])
		record, effects, err := decide(clone(before))
		if err == nil {
			_, err = x.carryOut(hash, before, record, effects, func(line) error {
				changed = true
				return nil
			})
		}
		errs = append(errs, err)
	}
	if changed {
		errs = append(errs, x.compact())
	}
	return errors.Join(errs...)
}

// carryOut keeps what a decision on the blob hash names returned, by write and then in memory, as Update says: it
// checks the record, removes the blob's bytes for a Removal, and writes the blob's new state when it changed. It
// returns the record kept. The caller holds the lock.
func (x *Index) carryOut(hash string, before, record bloblife.Record, effects bloblife.Effects,
	write func(line) error) (bloblife.Record, error) {
	owed, owes := x.owed[hash]
	switch {
	case effects.Removal != "" && before.Blob.Hash == "":
		return bloblife.Record{}, nil // no record to delete; Update removes any bytes
	case effects.Removal != "":
		if effects.Purge && !owes {
			owed = before.Blob
		}
		record = bloblife.Record{}
	case record.Blob.Hash != hash && (record.Blob.Hash != "" || before.Blob.Hash != ""):
		return before, NotItsRecord
	case effects.Purge && record.Blob.Hash != "":
		owed = record.Blob
	}
	next, last := lineOf(hash, record, owed), lineOf(hash, before, x.owed[hash])
	if next.equal(last) {
		return record, nil
	}
	if effects.Removal != "" {
		if err := x.store.Remove(hash); err != nil {
			return before, err
		}
	}
	if err := write(next); err != nil {
		return before, err
	}
	x.set(hash, record, owed)
	return record, nil
}

// Purges returns the blobs a purge is owed for, by their hashes, types and sizes, in the order of their hashes: a
// server purges each one's URLs (bloblife.Record's URLs) and then calls Purged.
func (x *Index) Purges() []contract.BlobRef {
	x.lock.Lock()
	defer x.lock.Unlock()
	owed := make([]contract.BlobRef, 0, len(x.owed))
	for _, hash := range slices.Sorted(maps.Keys(x.owed)) {
		owed = append(owed, x.owed[hash])
	}
	return owed
}

// Purged records that the purge owed for the blob hash names is done, so the index owes none for it. One owed for
// no such blob, or done before, is no error.
func (x *Index) Purged(hash string) error {
	x.lock.Lock()
	defer x.lock.Unlock()
	if x.closed {
		return journal.ErrClosed
	}
	if _, owes := x.owed[hash]; !owes {
		return nil
	}
	record := x.records[hash]
	if err := x.append(lineOf(hash, record, contract.BlobRef{})); err != nil {
		return err
	}
	x.set(hash, record, contract.BlobRef{})
	return nil
}

// Close closes the index's journal. Every call that changes the index after it returns journal.ErrClosed.
func (x *Index) Close() error {
	x.lock.Lock()
	defer x.lock.Unlock()
	x.closed = true
	return x.journal.Close()
}

// append writes a line at the journal's end. The caller holds the lock.
func (x *Index) append(l line) error {
	if err := x.journal.Append(l); err != nil {
		return err
	}
	x.lines++
	return nil
}

// isBloated reports whether the journal holds enough lines past what the index keeps to compact it. The caller holds
// the lock.
func (x *Index) isBloated() bool {
	kept := len(x.records) + len(x.owed)
	return x.lines > kept+max(kept, compactAfter)
}

// compact replaces the journal's lines with one for each blob the index keeps a record or an owed purge of. The
// caller holds the lock.
func (x *Index) compact() error {
	hashes := slices.Sorted(maps.Keys(x.records))
	for hash := range x.owed {
		if _, kept := x.records[hash]; !kept {
			hashes = append(hashes, hash)
		}
	}
	slices.Sort(hashes)
	err := x.journal.Compact(func(yield func(line) bool) {
		for _, hash := range hashes {
			if !yield(lineOf(hash, x.records[hash], x.owed[hash])) {
				return
			}
		}
	})
	if err == nil {
		x.lines = len(hashes)
	}
	return err
}

// logf writes a line to the index's log, when it has one.
func (x *Index) logf(format string, values ...any) {
	if x.log != nil {
		x.log(fmt.Sprintf(format, values...))
	}
}

// clone is record with its own copies of its lists, so neither the caller nor the index changes the other's.
func clone(record bloblife.Record) bloblife.Record {
	record.Owners, record.Holds = slices.Clone(record.Owners), slices.Clone(record.Holds)
	return record
}
