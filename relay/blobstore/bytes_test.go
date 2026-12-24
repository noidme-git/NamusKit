package blobstore_test

import (
	"testing"

	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/blobstore"
	"github.com/noidme-git/NamusKit/relay/blobstore/blobstoretest"
)

// TestBytesCountsTheBlobsTheIndexHolds: Bytes is the size of every blob the index holds a record of, as their records
// give it, kept as each decision changes them, as a deletion takes one away, and as a restart replays them.
func TestBytesCountsTheBlobsTheIndexHolds(t *testing.T) {
	removed := func(bloblife.Record) (bloblife.Record, bloblife.Effects, error) {
		return bloblife.Record{}, bloblife.Effects{Removal: bloblife.Unowned, Purge: true}, nil
	}
	refused := func(record bloblife.Record) (bloblife.Record, bloblife.Effects, error) {
		return record, bloblife.Effects{}, bloblife.NotOwner
	}
	steps := []struct {
		name   string
		hash   string
		decide blobstore.Decision
		want   int64
	}{
		{"a first blob", first, set(full(first)), 120_000},
		{"a second blob", second, set(plain(second)), 120_000 + 4<<20},
		{"a record kept again", first, set(full(first)), 120_000 + 4<<20},
		{"a decision refused", second, refused, 120_000 + 4<<20},
		{"a blob deleted", first, removed, 4 << 20},
		{"a deletion of a blob held no more", first, removed, 4 << 20},
	}
	dir := t.TempDir()
	store := &blobstoretest.Store{}
	index, err := blobstore.OpenIndex(store, indexOptions(dir))
	if err != nil {
		t.Fatal(err)
	}
	if got := index.Bytes(); got != 0 {
		t.Fatalf("a new index counts %d bytes, want none", got)
	}
	for _, step := range steps {
		_, _, _ = index.Update(step.hash, step.decide)
		if got := index.Bytes(); got != step.want {
			t.Fatalf("after %s, Bytes = %d, want %d", step.name, got, step.want)
		}
	}
	if err := index.Close(); err != nil {
		t.Fatal(err)
	}
	reopened := openIndex(t, store, indexOptions(dir))
	if got := reopened.Bytes(); got != 4<<20 {
		t.Fatalf("after a restart, Bytes = %d, want %d", got, 4<<20)
	}
}
