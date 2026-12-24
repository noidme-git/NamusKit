package blobstore_test

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"testing"

	"github.com/noidme-git/NamusKit/relay/blobstore"
	"github.com/noidme-git/NamusKit/relay/blobstore/blobstoretest"
)

// hashOf is the address a store keeps data under: its SHA-256, as 64 lowercase hex digits.
func hashOf(data []byte) string {
	sum := sha256.Sum256(data)
	return hex.EncodeToString(sum[:])
}

// openDisk opens a Disk on dir, closed when the test ends.
func openDisk(t *testing.T, dir string) *blobstore.Disk {
	t.Helper()
	disk, err := blobstore.OpenDisk(dir)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = disk.Close() })
	return disk
}

// files lists the regular files under dir, by their paths in it, with slashes.
func files(t *testing.T, dir string) []string {
	t.Helper()
	var found []string
	err := filepath.WalkDir(dir, func(path string, entry fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if !entry.IsDir() {
			relative, _ := filepath.Rel(dir, path)
			found = append(found, filepath.ToSlash(relative))
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	return found
}

// TestDiskKeepsTheContract: the store on a disk keeps every rule a blobstore.Store keeps, as the store in memory a
// server's tests use does.
func TestDiskKeepsTheContract(t *testing.T) {
	blobstoretest.Contract(t, func(t *testing.T) blobstore.Store {
		return openDisk(t, filepath.Join(t.TempDir(), "blobs"))
	})
}

// TestACrashMidWriteLeavesNoPartialBlob: a server that dies while it writes a blob, before it commits it, leaves no
// blob under the blob's hash, and the store opened again, as the server starts again, holds none of the part it wrote.
func TestACrashMidWriteLeavesNoPartialBlob(t *testing.T) {
	dir := filepath.Join(t.TempDir(), "blobs")
	data := []byte("the bytes of a photo, of which the server wrote only a part")
	writer := openDisk(t, dir)
	upload, err := writer.Create()
	if err != nil {
		t.Fatal(err)
	}
	if _, err := upload.Write(data[:20]); err != nil {
		t.Fatal(err)
	}

	// The server dies here: the upload is never committed or discarded. Another process opens the folder.
	reader := openDisk(t, dir)
	if blob, err := reader.Open(hashOf(data)); !errors.Is(err, fs.ErrNotExist) {
		if blob != nil {
			_ = blob.Close()
		}
		t.Fatalf("Open of the blob a crash cut short: %v, want fs.ErrNotExist", err)
	}
	if left := files(t, dir); len(left) != 0 {
		t.Fatalf("the store holds %q after it opened again, want nothing of the part written", left)
	}

	// The upload the dead server held can't be committed after all, and the blob uploaded again is whole.
	if err := upload.Commit(hashOf(data[:20])); err == nil {
		t.Fatal("a commit of the upload a store opened again cleared: nil error")
	}
	again, err := reader.Create()
	if err != nil {
		t.Fatal(err)
	}
	if _, err := again.Write(data); err != nil {
		t.Fatal(err)
	}
	if err := again.Commit(hashOf(data)); err != nil {
		t.Fatal(err)
	}
	blob, err := reader.Open(hashOf(data))
	if err != nil {
		t.Fatal(err)
	}
	defer blob.Close()
	if got, err := io.ReadAll(blob); err != nil || string(got) != string(data) {
		t.Fatalf("the blob uploaded again reads %q, %v", got, err)
	}
}

// TestDiskKeepsEachBlobInShardedFolders: a blob's file is at the first two pairs of its hash's digits, folder in
// folder, then its hash, so no folder holds more than a share of the blobs; the files and folders are the owner's
// alone.
func TestDiskKeepsEachBlobInShardedFolders(t *testing.T) {
	dir := filepath.Join(t.TempDir(), "blobs")
	disk := openDisk(t, dir)
	data := []byte("a sealed chunk")
	hash := hashOf(data)
	upload, err := disk.Create()
	if err != nil {
		t.Fatal(err)
	}
	if _, err := upload.Write(data); err != nil {
		t.Fatal(err)
	}
	if err := upload.Commit(hash); err != nil {
		t.Fatal(err)
	}
	want := hash[0:2] + "/" + hash[2:4] + "/" + hash
	if got := files(t, dir); len(got) != 1 || got[0] != want {
		t.Fatalf("the store's files are %q, want [%q]", got, want)
	}
	for _, path := range []string{dir, filepath.Join(dir, hash[0:2]), filepath.Join(dir, hash[0:2], hash[2:4]),
		filepath.Join(dir, filepath.FromSlash(want))} {
		info, err := os.Stat(path)
		if err != nil {
			t.Fatal(err)
		}
		if perm := info.Mode().Perm(); perm&0o077 != 0 {
			t.Errorf("%s has mode %v, want the owner's alone", path, perm)
		}
	}
}

// TestOpenDiskRefusesAFolderOthersMayWriteTo: a folder another user may write to could hold a file under a blob's
// hash that isn't its bytes, so a store refuses it.
func TestOpenDiskRefusesAFolderOthersMayWriteTo(t *testing.T) {
	dir := t.TempDir()
	if err := os.Chmod(dir, 0o777); err != nil {
		t.Fatal(err)
	}
	disk, err := blobstore.OpenDisk(dir)
	if !errors.Is(err, blobstore.OpenFolder) {
		if disk != nil {
			_ = disk.Close()
		}
		t.Fatalf("OpenDisk of a folder others may write to: %v, want OpenFolder", err)
	}
}
