package blobstoretest

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"strings"
	"sync"
	"testing"

	"github.com/noidme-git/NamusKit/relay/blobstore"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// Contract checks the rules every blobstore.Store keeps, as blobstore.Store and blobstore.Upload say, each in a
// subtest of its own, on a new store that open makes for it. A store passes them all; a new kind of store, such as one
// on object storage, runs them in its own tests.
func Contract(t *testing.T, open func(t *testing.T) blobstore.Store) {
	t.Helper()
	tests := []struct {
		name  string
		check func(t *testing.T, store blobstore.Store)
	}{
		{"a committed blob reads back whole, from any place", committedReadsBack},
		{"an upload reads back what's written before it's committed", uploadReadsBack},
		{"no reader sees a blob before its upload is committed, nor after it's discarded", unseenUntilCommitted},
		{"bytes are never kept under a hash that isn't theirs", wrongHashRefused},
		{"a name that isn't a hash is refused", notAHashRefused},
		{"a blob removed is gone, and removing it again is no error", removeIsIdempotent},
		{"the same bytes committed twice are one blob", committedTwice},
		{"an upload that ended takes nothing more", endedUploadRefuses},
		{"uploads from several goroutines at once each keep their own bytes", concurrentUploads},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			test.check(t, open(t))
		})
	}
}

// hashOf is data's address in a store: its SHA-256, as 64 lowercase hex digits.
func hashOf(data []byte) string {
	sum := sha256.Sum256(data)
	return hex.EncodeToString(sum[:])
}

// put writes data to a new upload and commits it under its hash.
func put(t *testing.T, store blobstore.Store, data []byte) string {
	t.Helper()
	upload, err := store.Create()
	if err != nil {
		t.Fatal(err)
	}
	defer upload.Discard()
	if n, err := upload.Write(data); err != nil || n != len(data) {
		t.Fatalf("Write took %d of %d bytes: %v", n, len(data), err)
	}
	hash := hashOf(data)
	if err := upload.Commit(hash); err != nil {
		t.Fatalf("Commit: %v", err)
	}
	return hash
}

// read reads the blob whose hash is hash whole.
func read(t *testing.T, store blobstore.Store, hash string) []byte {
	t.Helper()
	blob, err := store.Open(hash)
	if err != nil {
		t.Fatalf("Open: %v", err)
	}
	defer blob.Close()
	data, err := io.ReadAll(blob)
	if err != nil {
		t.Fatalf("reading the blob: %v", err)
	}
	return data
}

// absent checks that the store holds no blob under hash.
func absent(t *testing.T, store blobstore.Store, hash string) {
	t.Helper()
	blob, err := store.Open(hash)
	if !errors.Is(err, fs.ErrNotExist) {
		if blob != nil {
			_ = blob.Close()
		}
		t.Fatalf("Open of a blob the store shouldn't hold: %v, want fs.ErrNotExist", err)
	}
}

func committedReadsBack(t *testing.T, store blobstore.Store) {
	data := []byte(strings.Repeat("the bytes of a photo; ", 1000))
	hash := put(t, store, data)
	if got := read(t, store, hash); string(got) != string(data) {
		t.Fatalf("the blob reads %d bytes, not the %d committed", len(got), len(data))
	}
	blob, err := store.Open(hash)
	if err != nil {
		t.Fatal(err)
	}
	defer blob.Close()
	if size, err := blob.Seek(0, io.SeekEnd); err != nil || size != int64(len(data)) {
		t.Fatalf("Seek to the end: %d, %v; want %d", size, err, len(data))
	}
	if _, err := blob.Seek(100, io.SeekStart); err != nil {
		t.Fatal(err)
	}
	part := make([]byte, 50)
	if _, err := io.ReadFull(blob, part); err != nil || string(part) != string(data[100:150]) {
		t.Fatalf("a range of the blob reads %q, %v", part, err)
	}
}

func uploadReadsBack(t *testing.T, store blobstore.Store) {
	upload, err := store.Create()
	if err != nil {
		t.Fatal(err)
	}
	defer upload.Discard()
	for _, part := range []string{"\xff\xd8\xff", " a picture's bytes"} {
		if _, err := upload.Write([]byte(part)); err != nil {
			t.Fatal(err)
		}
	}
	got, err := io.ReadAll(io.NewSectionReader(upload, 0, 1<<20))
	if err != nil || string(got) != "\xff\xd8\xff a picture's bytes" {
		t.Fatalf("the upload reads back %q, %v", got, err)
	}
}

func unseenUntilCommitted(t *testing.T, store blobstore.Store) {
	data := []byte("a blob written but never committed")
	hash := hashOf(data)
	upload, err := store.Create()
	if err != nil {
		t.Fatal(err)
	}
	if _, err := upload.Write(data); err != nil {
		t.Fatal(err)
	}
	absent(t, store, hash)
	if err := upload.Discard(); err != nil {
		t.Fatal(err)
	}
	absent(t, store, hash)
	if err := upload.Commit(hash); err == nil {
		t.Fatal("Commit after Discard: nil error")
	}
	absent(t, store, hash)
}

func wrongHashRefused(t *testing.T, store blobstore.Store) {
	data, other := []byte("the bytes uploaded"), []byte("the bytes the request claimed")
	upload, err := store.Create()
	if err != nil {
		t.Fatal(err)
	}
	defer upload.Discard()
	if _, err := upload.Write(data); err != nil {
		t.Fatal(err)
	}
	if err := upload.Commit(hashOf(other)); !errors.Is(err, blobstore.NotItsHash) {
		t.Fatalf("Commit under another's hash: %v, want NotItsHash", err)
	}
	absent(t, store, hashOf(other))
	absent(t, store, hashOf(data))
}

func notAHashRefused(t *testing.T, store blobstore.Store) {
	zeros := strings.Repeat("0", 64)
	upload, err := store.Create()
	if err != nil {
		t.Fatal(err)
	}
	defer upload.Discard()
	for _, name := range []string{"", "../../etc/passwd", "../" + zeros[3:], "ab/cd/" + zeros[6:], "..",
		strings.ToUpper(hashOf(nil)), zeros[1:], zeros + "0", zeros[1:] + "\x00"} {
		blob, err := store.Open(name)
		if blob != nil {
			_ = blob.Close()
		}
		for method, err := range map[string]error{"Open": err, "Remove": store.Remove(name),
			"Commit": upload.Commit(name)} {
			if !errors.Is(err, nostr.NotLowercaseHex) {
				t.Errorf("%s(%q): %v, want nostr.NotLowercaseHex", method, name, err)
			}
		}
	}
}

func removeIsIdempotent(t *testing.T, store blobstore.Store) {
	data := []byte("a blob that goes")
	hash := put(t, store, data)
	for range 2 {
		if err := store.Remove(hash); err != nil {
			t.Fatalf("Remove: %v", err)
		}
		absent(t, store, hash)
	}
	if err := store.Remove(hashOf([]byte("a blob never held"))); err != nil {
		t.Fatalf("Remove of a blob never held: %v", err)
	}
}

func committedTwice(t *testing.T, store blobstore.Store) {
	data := []byte("a photo two sellers upload")
	first, second := put(t, store, data), put(t, store, data)
	if first != second || string(read(t, store, first)) != string(data) {
		t.Fatal("the same bytes committed twice don't read back as one blob")
	}
	if err := store.Remove(first); err != nil {
		t.Fatal(err)
	}
	absent(t, store, first)
}

func endedUploadRefuses(t *testing.T, store blobstore.Store) {
	data := []byte("a blob committed once")
	hash := hashOf(data)
	upload, err := store.Create()
	if err != nil {
		t.Fatal(err)
	}
	if _, err := upload.Write(data); err != nil {
		t.Fatal(err)
	}
	if err := upload.Commit(hash); err != nil {
		t.Fatal(err)
	}
	if _, err := upload.Write([]byte("more")); !errors.Is(err, fs.ErrClosed) {
		t.Errorf("Write after Commit: %v, want fs.ErrClosed", err)
	}
	if _, err := upload.ReadAt(make([]byte, 1), 0); !errors.Is(err, fs.ErrClosed) {
		t.Errorf("ReadAt after Commit: %v, want fs.ErrClosed", err)
	}
	if err := upload.Commit(hash); !errors.Is(err, fs.ErrClosed) {
		t.Errorf("Commit after Commit: %v, want fs.ErrClosed", err)
	}
	for range 2 {
		if err := upload.Discard(); err != nil {
			t.Errorf("Discard after Commit: %v", err)
		}
	}
	if got := read(t, store, hash); string(got) != string(data) {
		t.Fatalf("the blob reads %q after its upload was discarded, want it kept", got)
	}
}

func concurrentUploads(t *testing.T, store blobstore.Store) {
	const count = 8
	var wait sync.WaitGroup
	errs := make(chan error, count)
	for index := range count {
		wait.Go(func() {
			data := []byte(fmt.Sprintf("blob %d: %s", index, strings.Repeat("x", 4096*index)))
			upload, err := store.Create()
			if err != nil {
				errs <- err
				return
			}
			defer upload.Discard()
			if _, err := upload.Write(data); err != nil {
				errs <- err
				return
			}
			errs <- upload.Commit(hashOf(data))
		})
	}
	wait.Wait()
	close(errs)
	for err := range errs {
		if err != nil {
			t.Fatal(err)
		}
	}
	for index := range count {
		data := []byte(fmt.Sprintf("blob %d: %s", index, strings.Repeat("x", 4096*index)))
		if got := read(t, store, hashOf(data)); string(got) != string(data) {
			t.Fatalf("blob %d reads %d bytes, want %d", index, len(got), len(data))
		}
	}
}
