package blobstoretest_test

import (
	"testing"

	"github.com/noidme-git/NamusKit/relay/blobstore"
	"github.com/noidme-git/NamusKit/relay/blobstore/blobstoretest"
)

// TestStoreKeepsTheContract: the store in memory keeps every rule a blobstore.Store keeps, as Disk does, so a
// server's tests that use it in place of a disk see what a server on a disk would.
func TestStoreKeepsTheContract(t *testing.T) {
	blobstoretest.Contract(t, func(*testing.T) blobstore.Store { return &blobstoretest.Store{} })
}
