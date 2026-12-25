package blobstore

import (
	"maps"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/contract"
)

// TestTheIndexKeepsAKeyOnlyWhileARecordNamesIt: the index keeps a key among the owners it gives blobs by (Owned) only
// while a record it holds names the key, so what it keeps of them grows with its records, at most
// bloblife.MostOwners a blob, and a key that no longer owns a blob costs it nothing.
func TestTheIndexKeepsAKeyOnlyWhileARecordNamesIt(t *testing.T) {
	alice, bob := strings.Repeat("a1", 32), strings.Repeat("b2", 32)
	first, second := strings.Repeat("0f", 32), strings.Repeat("1e", 32)
	record := func(hash string, owners ...string) bloblife.Record {
		return bloblife.Record{Blob: contract.BlobRef{Hash: hash, Size: 1}, Owners: owners}
	}
	x := &Index{records: map[string]bloblife.Record{}, owned: map[string]map[string]bool{},
		owed: map[string]contract.BlobRef{}}
	steps := []struct {
		name   string
		hash   string
		record bloblife.Record
		want   map[string]int // how many blobs the index keeps for each key
	}{
		{"a blob of two keys", first, record(first, alice, bob), map[string]int{alice: 1, bob: 1}},
		{"another of one", second, record(second, alice), map[string]int{alice: 2, bob: 1}},
		{"the first no longer bob's", first, record(first, alice), map[string]int{alice: 2}},
		{"the second deleted", second, bloblife.Record{}, map[string]int{alice: 1}},
		{"the first deleted", first, bloblife.Record{}, map[string]int{}},
	}
	for _, step := range steps {
		x.set(step.hash, step.record, contract.BlobRef{})
		got := map[string]int{}
		for key, hashes := range x.owned {
			got[key] = len(hashes)
		}
		if !maps.Equal(got, step.want) {
			t.Errorf("%s: the index keeps %v blobs for each key, want %v", step.name, got, step.want)
		}
	}
}
