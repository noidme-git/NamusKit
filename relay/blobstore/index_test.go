package blobstore_test

import (
	"errors"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/blobstore"
	"github.com/noidme-git/NamusKit/relay/blobstore/blobstoretest"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// start is when the tests' clocks start.
var start = time.Date(2026, 12, 24, 10, 0, 0, 0, time.UTC)

// The keys that own the tests' blobs, made up for them.
var (
	alice = strings.Repeat("a1", 32)
	bob   = strings.Repeat("b2", 32)
)

// full is a record with every field set, as a blob a moderator looks at after several checks has: the index keeps
// each field.
func full(hash string) bloblife.Record {
	return bloblife.Record{
		Blob:         contract.BlobRef{Hash: hash, Type: "image/jpeg", Size: 120_000},
		Owners:       []string{alice, bob},
		Stored:       start,
		LastUploaded: start.Add(time.Hour),
		Safety:       contract.SafetyFlagged,
		Label:        "nudity",
		Quarantined:  true,
		NextCheck:    start.Add(2 * time.Hour),
		Tries:        3,
		Referenced:   start.Add(90 * time.Minute),
		Holds:        []string{"T-2026-0001", "T-2026-0002"},
	}
}

// plain is a record of a clean blob one key uploaded, named by no event yet.
func plain(hash string) bloblife.Record {
	return bloblife.Record{
		Blob:         contract.BlobRef{Hash: hash, Type: "application/octet-stream", Size: 4 << 20},
		Owners:       []string{alice},
		Stored:       start,
		LastUploaded: start,
		Safety:       contract.SafetyClean,
	}
}

// hashes the tests' blobs are kept under, made up for them.
var (
	first  = strings.Repeat("0f", 32)
	second = strings.Repeat("1e", 32)
	third  = strings.Repeat("2d", 32)
)

// indexOptions are the options of an index's journal in dir.
func indexOptions(dir string) journal.Options {
	return journal.Options{Dir: dir, Name: "blobs", Random: testkit.Random("index")}
}

// openIndex opens the index in dir over store, closed when the test ends.
func openIndex(t *testing.T, store blobstore.Store, options journal.Options) *blobstore.Index {
	t.Helper()
	index, err := blobstore.OpenIndex(store, options)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = index.Close() })
	return index
}

// set returns a decision that sets the blob's record to record, with no effects.
func set(record bloblife.Record) blobstore.Decision {
	return func(bloblife.Record) (bloblife.Record, bloblife.Effects, error) {
		return record, bloblife.Effects{}, nil
	}
}

// records lists the index's records.
func records(index *blobstore.Index) []bloblife.Record {
	return slices.Collect(index.Records())
}

// TestFullRecordSetsEveryField: the record the tests round-trip sets every field of bloblife.Record, so a field the
// record gains fails here until the tests, and the index, keep it too.
func TestFullRecordSetsEveryField(t *testing.T) {
	value := reflect.ValueOf(full(first))
	for index := range value.NumField() {
		if value.Field(index).IsZero() {
			t.Errorf("full leaves %s unset: set it, and check the index keeps it", value.Type().Field(index).Name)
		}
	}
}

// TestTheIndexReplaysEveryRecordAfterARestart: the records an index kept, each field of each, come back as they were
// last kept when the index is opened again, as after a restart or a crash, and a blob deleted stays gone.
func TestTheIndexReplaysEveryRecordAfterARestart(t *testing.T) {
	dir := t.TempDir()
	store := &blobstoretest.Store{}
	index := openIndex(t, store, indexOptions(dir))
	changed := plain(second)
	changed.Owners = []string{alice, bob}
	steps := []struct {
		hash   string
		decide blobstore.Decision
	}{
		{first, set(plain(first))},
		{second, set(plain(second))},
		{third, set(plain(third))},
		{first, set(full(first))},
		{second, set(changed)},
		{third, func(record bloblife.Record) (bloblife.Record, bloblife.Effects, error) {
			return record, bloblife.Effects{Removal: bloblife.Unowned, Purge: true}, nil
		}},
	}
	for _, step := range steps {
		if _, _, err := index.Update(step.hash, step.decide); err != nil {
			t.Fatal(err)
		}
	}
	want := []bloblife.Record{full(first), changed}
	if got := records(index); !reflect.DeepEqual(got, want) {
		t.Fatalf("the index holds %+v, want %+v", got, want)
	}
	if err := index.Close(); err != nil {
		t.Fatal(err)
	}

	again := openIndex(t, store, indexOptions(dir))
	if got := records(again); !reflect.DeepEqual(got, want) {
		t.Fatalf("the index opened again holds %+v, want %+v", got, want)
	}
	for hash, want := range map[string]bloblife.Record{first: full(first), second: changed, third: {}} {
		if got := again.Record(hash); !reflect.DeepEqual(got, want) {
			t.Errorf("Record(%s…) = %+v, want %+v", hash[:4], got, want)
		}
	}
}

// TestADeletedBlobsBytesGoBeforeItsRecord: a decision whose effects delete the blob removes its bytes from the store,
// then its record, so a crash between the two leaves a record the next decision deletes again, never bytes no record
// names; and a store that can't remove the bytes leaves the record as it was.
func TestADeletedBlobsBytesGoBeforeItsRecord(t *testing.T) {
	store := &blobstoretest.Store{}
	index := openIndex(t, store, indexOptions(t.TempDir()))
	data := []byte("a photo of a listing that was deleted")
	hash := hashOf(data)
	upload, err := store.Create()
	if err != nil {
		t.Fatal(err)
	}
	if _, err := upload.Write(data); err != nil {
		t.Fatal(err)
	}
	if _, _, err := index.Update(hash, func(record bloblife.Record) (bloblife.Record, bloblife.Effects, error) {
		return plain(hash), bloblife.Effects{}, upload.Commit(hash)
	}); err != nil {
		t.Fatal(err)
	}

	record, effects, err := index.Update(hash, func(record bloblife.Record) (bloblife.Record, bloblife.Effects, error) {
		if blob, err := store.Open(hash); err != nil {
			t.Errorf("the bytes went before the decision: %v", err)
		} else {
			_ = blob.Close()
		}
		return record, bloblife.Effects{Removal: bloblife.Orphaned, Purge: true}, nil
	})
	if err != nil || !reflect.DeepEqual(record, bloblife.Record{}) || effects.Removal != bloblife.Orphaned {
		t.Fatalf("Update deleting the blob: %+v, %+v, %v", record, effects, err)
	}
	if blob, err := store.Open(hash); !errors.Is(err, fs.ErrNotExist) {
		if blob != nil {
			_ = blob.Close()
		}
		t.Fatalf("Open after the deletion: %v, want fs.ErrNotExist", err)
	}
	if got := index.Record(hash); !reflect.DeepEqual(got, bloblife.Record{}) {
		t.Fatalf("the record after the deletion is %+v, want none", got)
	}
}

// failingStore is a store whose Remove fails.
type failingStore struct {
	blobstore.Store
}

func (failingStore) Remove(string) error { return errors.New("the volume is read-only") }

// TestAStoreThatCantDeleteKeepsTheRecord: when the store can't remove a blob's bytes, its record stays as it was,
// so the next sweep deletes it again.
func TestAStoreThatCantDeleteKeepsTheRecord(t *testing.T) {
	index := openIndex(t, failingStore{&blobstoretest.Store{}}, indexOptions(t.TempDir()))
	if _, _, err := index.Update(first, set(plain(first))); err != nil {
		t.Fatal(err)
	}
	_, _, err := index.Update(first, func(record bloblife.Record) (bloblife.Record, bloblife.Effects, error) {
		record.Referenced = start.Add(time.Hour)
		return record, bloblife.Effects{Removal: bloblife.Expired, Purge: true}, nil
	})
	if err == nil {
		t.Fatal("Update with a store that can't delete: nil error")
	}
	if got := index.Record(first); !reflect.DeepEqual(got, plain(first)) {
		t.Fatalf("the record is %+v, want it as it was", got)
	}
	if owed := index.Purges(); len(owed) != 0 {
		t.Fatalf("the index owes purges of %v for a blob it kept, want none", owed)
	}
}

// TestUpdateRefusesWhatIsntOneBlobsDecision: a hash that isn't one, a decision's error, and a record of another blob,
// or of none without a deletion, change nothing.
func TestUpdateRefusesWhatIsntOneBlobsDecision(t *testing.T) {
	index := openIndex(t, &blobstoretest.Store{}, indexOptions(t.TempDir()))
	if _, _, err := index.Update(first, set(plain(first))); err != nil {
		t.Fatal(err)
	}
	refused := errors.New("not an owner")
	tests := []struct {
		name   string
		hash   string
		decide blobstore.Decision
		want   error
	}{
		{"a hash that isn't one", "../" + first[3:], set(plain(first)), nostr.NotLowercaseHex},
		{"the decision's error", first, func(record bloblife.Record) (bloblife.Record, bloblife.Effects, error) {
			return full(first), bloblife.Effects{}, refused
		}, refused},
		{"another blob's record", first, set(plain(second)), blobstore.NotItsRecord},
		{"no record, with no deletion", first, set(bloblife.Record{}), blobstore.NotItsRecord},
		{"a new blob's record under another hash", second, set(plain(third)), blobstore.NotItsRecord},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if _, _, err := index.Update(test.hash, test.decide); !errors.Is(err, test.want) {
				t.Fatalf("Update: %v, want %v", err, test.want)
			}
			if got := records(index); !reflect.DeepEqual(got, []bloblife.Record{plain(first)}) {
				t.Fatalf("the index holds %+v after a refusal, want it unchanged", got)
			}
		})
	}
}

// fullVolume is the system's files, whose writes fail while *full is set, as on a state volume with no space left.
type fullVolume struct {
	journal.Files
	full *bool
}

func (v fullVolume) OpenFile(path string, flag int, mode fs.FileMode) (journal.File, error) {
	file, err := v.Files.OpenFile(path, flag, mode)
	if err != nil {
		return nil, err
	}
	return fullFile{File: file, full: v.full}, nil
}

// fullFile is a file on a fullVolume.
type fullFile struct {
	journal.File
	full *bool
}

func (f fullFile) Write(data []byte) (int, error) {
	if *f.full {
		return 0, errors.New("no space left on the volume")
	}
	return f.File.Write(data)
}

// TestAnUpdateThatKeepsNoRecordOfANewBlobLeavesNoBytes: when a decision on a blob the index holds no record of has
// committed its upload, as a new blob's decision does, and the update then keeps no record of it, because the
// decision failed, gave another blob's record, gave none or deleted it, or the journal couldn't keep the record, its
// bytes go too, so the store never holds bytes no record names, which no sweep would ever find.
func TestAnUpdateThatKeepsNoRecordOfANewBlobLeavesNoBytes(t *testing.T) {
	refused := errors.New("the uploader is banned")
	tests := []struct {
		name    string
		full    bool // whether the journal's volume is full
		decide  func(hash string) (bloblife.Record, bloblife.Effects, error)
		wantErr error
	}{
		{"the decision fails", false, func(string) (bloblife.Record, bloblife.Effects, error) {
			return bloblife.Record{}, bloblife.Effects{}, refused
		}, refused},
		{"another blob's record", false, func(string) (bloblife.Record, bloblife.Effects, error) {
			return plain(first), bloblife.Effects{}, nil
		}, blobstore.NotItsRecord},
		{"a journal that can't keep the record", true, func(hash string) (bloblife.Record, bloblife.Effects, error) {
			return plain(hash), bloblife.Effects{}, nil
		}, nil},
		{"no record", false, func(string) (bloblife.Record, bloblife.Effects, error) {
			return bloblife.Record{}, bloblife.Effects{}, nil
		}, nil},
		{"a deletion", false, func(hash string) (bloblife.Record, bloblife.Effects, error) {
			return plain(hash), bloblife.Effects{Removal: bloblife.TakenDown, Purge: true}, nil
		}, nil},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			store := &blobstoretest.Store{}
			full := false
			options := indexOptions(t.TempDir())
			options.Files = fullVolume{Files: journal.SystemFiles(), full: &full}
			index := openIndex(t, store, options)
			data := []byte("a photo whose update ends with " + test.name)
			hash := hashOf(data)
			upload, err := store.Create()
			if err != nil {
				t.Fatal(err)
			}
			defer upload.Discard()
			if _, err := upload.Write(data); err != nil {
				t.Fatal(err)
			}
			full = test.full
			_, _, err = index.Update(hash, func(bloblife.Record) (bloblife.Record, bloblife.Effects, error) {
				if err := upload.Commit(hash); err != nil {
					return bloblife.Record{}, bloblife.Effects{}, err
				}
				return test.decide(hash)
			})
			full = false
			switch {
			case test.full && err == nil:
				t.Fatal("Update with a full journal: nil error")
			case !test.full && !errors.Is(err, test.wantErr):
				t.Fatalf("Update: %v, want %v", err, test.wantErr)
			}
			if got := index.Record(hash); !reflect.DeepEqual(got, bloblife.Record{}) {
				t.Fatalf("the index keeps %+v, want no record", got)
			}
			if blob, err := store.Open(hash); !errors.Is(err, fs.ErrNotExist) {
				if blob != nil {
					_ = blob.Close()
				}
				t.Fatalf("Open of bytes no record names: %v, want fs.ErrNotExist", err)
			}
		})
	}
}

// TestAPurgeOwedOutlastsARestartUntilItsDone: a decision that asks for a purge leaves the blob owed one, by its
// hash, type and size, which the server purges and then marks done; an index opened again still owes what wasn't.
func TestAPurgeOwedOutlastsARestartUntilItsDone(t *testing.T) {
	dir := t.TempDir()
	store := &blobstoretest.Store{}
	index := openIndex(t, store, indexOptions(dir))
	quarantined := full(first)
	for _, hash := range []string{first, second} {
		if _, _, err := index.Update(hash, set(plain(hash))); err != nil {
			t.Fatal(err)
		}
	}
	if _, _, err := index.Update(first, func(bloblife.Record) (bloblife.Record, bloblife.Effects, error) {
		return quarantined, bloblife.Effects{Purge: true}, nil
	}); err != nil {
		t.Fatal(err)
	}
	if _, _, err := index.Update(second, func(record bloblife.Record) (bloblife.Record, bloblife.Effects, error) {
		return record, bloblife.Effects{Removal: bloblife.TakenDown, Purge: true}, nil
	}); err != nil {
		t.Fatal(err)
	}
	want := []contract.BlobRef{quarantined.Blob, plain(second).Blob}
	if got := index.Purges(); !reflect.DeepEqual(got, want) {
		t.Fatalf("Purges = %v, want %v", got, want)
	}
	if err := index.Purged(first); err != nil {
		t.Fatal(err)
	}
	if err := index.Close(); err != nil {
		t.Fatal(err)
	}

	again := openIndex(t, store, indexOptions(dir))
	if got := again.Purges(); !reflect.DeepEqual(got, want[1:]) {
		t.Fatalf("Purges after a restart = %v, want %v", got, want[1:])
	}
	if got := again.Record(first); !reflect.DeepEqual(got, quarantined) {
		t.Fatalf("the record whose purge was done is %+v, want it kept", got)
	}
	if err := again.Purged(second); err != nil {
		t.Fatal(err)
	}
	if err := again.Purged(third); err != nil {
		t.Fatalf("Purged of a blob that owes none: %v", err)
	}
	if got := again.Purges(); len(got) != 0 {
		t.Fatalf("Purges after both were done = %v, want none", got)
	}
}

// TestTheIndexCountsItsBlobsAndThePurgesItOwes: Blobs counts each blob the index keeps anything of, its record or a
// purge it owes for a blob it no longer holds, so a quota that caps it bounds what the index keeps in memory; a blob
// gone, its purge done, counts no more.
func TestTheIndexCountsItsBlobsAndThePurgesItOwes(t *testing.T) {
	index := openIndex(t, &blobstoretest.Store{}, indexOptions(t.TempDir()))
	checkBlobs := func(when string, want int) {
		t.Helper()
		if got := index.Blobs(); got != want {
			t.Errorf("%s: Blobs = %d, want %d", when, got, want)
		}
	}
	checkBlobs("empty", 0)
	for _, hash := range []string{first, second} {
		if _, _, err := index.Update(hash, set(plain(hash))); err != nil {
			t.Fatal(err)
		}
	}
	checkBlobs("with two records", 2)
	if _, _, err := index.Update(first, func(record bloblife.Record) (bloblife.Record, bloblife.Effects, error) {
		return record, bloblife.Effects{Purge: true}, nil
	}); err != nil {
		t.Fatal(err)
	}
	checkBlobs("with two records, one owing a purge", 2)
	if _, _, err := index.Update(second, func(record bloblife.Record) (bloblife.Record, bloblife.Effects, error) {
		return record, bloblife.Effects{Removal: bloblife.TakenDown, Purge: true}, nil
	}); err != nil {
		t.Fatal(err)
	}
	checkBlobs("with a record, and a purge owed for a blob gone", 2)
	if err := index.Purged(second); err != nil {
		t.Fatal(err)
	}
	checkBlobs("once the purge for the blob gone is done", 1)
}

// TestOwnedGivesTheRecordsOfOneKeysBlobs: Owned gives the records of the blobs a key owns, in the order of their
// hashes, as the index holds them: a blob the key no longer owns, and one deleted, leave them; a key that owns no
// blob has none; and the index opened again gives the same.
func TestOwnedGivesTheRecordsOfOneKeysBlobs(t *testing.T) {
	dir := t.TempDir()
	store := &blobstoretest.Store{}
	index := openIndex(t, store, indexOptions(dir))
	bobs, alicesAlone := plain(third), full(first)
	bobs.Owners, alicesAlone.Owners = []string{bob}, []string{alice}
	owned := func(index *blobstore.Index, key string) []bloblife.Record { return slices.Collect(index.Owned(key)) }
	check := func(when string, index *blobstore.Index, want map[string][]bloblife.Record) {
		t.Helper()
		for key, records := range want {
			if got := owned(index, key); !reflect.DeepEqual(got, records) {
				t.Errorf("%s: Owned(%s…) = %+v, want %+v", when, key[:4], got, records)
			}
		}
	}
	for hash, record := range map[string]bloblife.Record{first: full(first), second: plain(second), third: bobs} {
		if _, _, err := index.Update(hash, set(record)); err != nil {
			t.Fatal(err)
		}
	}
	carol := strings.Repeat("c3", 32)
	check("three blobs, one owned by both keys", index, map[string][]bloblife.Record{
		alice: {full(first), plain(second)}, bob: {full(first), bobs}, carol: nil})
	if _, _, err := index.Update(first, set(alicesAlone)); err != nil {
		t.Fatal(err)
	}
	if _, _, err := index.Update(second, func(record bloblife.Record) (bloblife.Record, bloblife.Effects, error) {
		return record, bloblife.Effects{Removal: bloblife.Unowned}, nil
	}); err != nil {
		t.Fatal(err)
	}
	want := map[string][]bloblife.Record{alice: {alicesAlone}, bob: {bobs}, carol: nil}
	check("once bob no longer owns the first, and the second is deleted", index, want)
	if err := index.Close(); err != nil {
		t.Fatal(err)
	}
	check("opened again", openIndex(t, store, indexOptions(dir)), want)
}

// syncCounter is the system's files, whose syncs it counts and skips: these tests check what an index writes and how
// often it syncs, not that the disk keeps it, which package journal's tests check.
type syncCounter struct {
	journal.Files
	syncs *int
}

// counted is the system's files, counting their syncs in syncs.
func counted(syncs *int) syncCounter {
	return syncCounter{Files: journal.SystemFiles(), syncs: syncs}
}

func (c syncCounter) OpenFile(path string, flag int, mode fs.FileMode) (journal.File, error) {
	file, err := c.Files.OpenFile(path, flag, mode)
	if err != nil {
		return nil, err
	}
	return countedFile{File: file, syncs: c.syncs}, nil
}

func (c syncCounter) SyncDir(string) error {
	*c.syncs++
	return nil
}

// countedFile is a file whose syncs a syncCounter counts.
type countedFile struct {
	journal.File
	syncs *int
}

func (f countedFile) Sync() error {
	*f.syncs++
	return nil
}

// TestUpdateEachWritesEveryChangeAtOnce: a pass over every record, as a sweep makes, writes all it changed and
// deleted in one step, syncing the disk a couple of times however many records it changed, and what it wrote comes
// back after a restart.
func TestUpdateEachWritesEveryChangeAtOnce(t *testing.T) {
	dir := t.TempDir()
	store := &blobstoretest.Store{}
	syncs := 0
	options := indexOptions(dir)
	options.Files = counted(&syncs)
	index := openIndex(t, store, options)
	const count = 200
	var hashes []string
	for n := range count {
		hash := hashOf([]byte{byte(n), byte(n >> 8)})
		hashes = append(hashes, hash)
		if _, _, err := index.Update(hash, set(plain(hash))); err != nil {
			t.Fatal(err)
		}
	}
	referenced := start.Add(3 * time.Hour)
	syncs = 0
	err := index.UpdateEach(func(record bloblife.Record) (bloblife.Record, bloblife.Effects, error) {
		if record.Blob.Hash == hashes[0] {
			return record, bloblife.Effects{Removal: bloblife.Orphaned, Purge: true}, nil
		}
		record.Referenced = referenced
		return record, bloblife.Effects{}, nil
	})
	if err != nil {
		t.Fatal(err)
	}
	if syncs > 2 {
		t.Fatalf("a pass over %d records synced %d times, want at most 2", count, syncs)
	}
	if err := index.Close(); err != nil {
		t.Fatal(err)
	}
	again := openIndex(t, store, indexOptions(dir))
	kept := records(again)
	if len(kept) != count-1 {
		t.Fatalf("the index opened again holds %d records, want %d", len(kept), count-1)
	}
	for _, record := range kept {
		if record.Blob.Hash == hashes[0] || !record.Referenced.Equal(referenced) {
			t.Fatalf("the index opened again holds %+v", record)
		}
	}
	if owed := again.Purges(); len(owed) != 1 || owed[0].Hash != hashes[0] {
		t.Fatalf("Purges after the pass = %v, want the deleted blob's", owed)
	}
}

// TestTheJournalStaysNearTheSizeOfWhatItHolds: an index that changes one record many times keeps a journal near the
// size of its records, not of every change, and the last change comes back after a restart.
func TestTheJournalStaysNearTheSizeOfWhatItHolds(t *testing.T) {
	dir := t.TempDir()
	store := &blobstoretest.Store{}
	syncs := 0
	options := indexOptions(dir)
	options.Files = counted(&syncs)
	index := openIndex(t, store, options)
	record := plain(first)
	for n := range 5000 {
		record.Referenced = start.Add(time.Duration(n) * time.Minute)
		if _, _, err := index.Update(first, set(record)); err != nil {
			t.Fatal(err)
		}
	}
	file, err := os.Open(filepath.Join(dir, "blobs"))
	if err != nil {
		t.Fatal(err)
	}
	data, err := io.ReadAll(file)
	_ = file.Close()
	if err != nil {
		t.Fatal(err)
	}
	if lines := strings.Count(string(data), "\n"); lines > 2100 {
		t.Fatalf("the journal holds %d lines for one record changed 5000 times, want it compacted", lines)
	}
	if err := index.Close(); err != nil {
		t.Fatal(err)
	}
	if got := openIndex(t, store, indexOptions(dir)).Record(first); !reflect.DeepEqual(got, record) {
		t.Fatalf("the record after a restart is %+v, want the last change", got)
	}
}
