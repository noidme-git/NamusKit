package blobstore

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"io"
	"io/fs"
	"maps"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

// These tests give a Disk a folder that records each step it takes and fails at a chosen one, as a full disk or a
// crash would; everything else they check through another Disk on the same folder, as another process sees it.

// fault is the error a faulty step fails with.
var fault = errors.New("a fault the test made")

// faultyFolder is a folder that records each step, by its verb and its name, and fails the step whose verb and name
// are failAt; when crash is set, every step after it fails too, as if the server had stopped there, so nothing it would
// do to clean up happens.
type faultyFolder struct {
	inner  folder
	failAt string
	crash  bool
	failed bool
	steps  []string
}

// step records a step, and says whether it fails.
func (f *faultyFolder) step(verb, name string) bool {
	step := verb + " " + name
	f.steps = append(f.steps, step)
	if f.failed && f.crash || step == f.failAt {
		f.failed = true
		return true
	}
	return false
}

func (f *faultyFolder) OpenFile(name string, flag int, mode fs.FileMode) (file, error) {
	if f.step("open", name) {
		return nil, fault
	}
	opened, err := f.inner.OpenFile(name, flag, mode)
	if err != nil {
		return nil, err
	}
	return faultyFile{file: opened, folder: f, name: name}, nil
}

func (f *faultyFolder) Mkdir(name string, mode fs.FileMode) error {
	if f.step("mkdir", name) {
		return fault
	}
	return f.inner.Mkdir(name, mode)
}

func (f *faultyFolder) Rename(from, to string) error {
	if f.step("rename", to) {
		return fault
	}
	return f.inner.Rename(from, to)
}

func (f *faultyFolder) Remove(name string) error {
	if f.step("remove", name) {
		return fault
	}
	return f.inner.Remove(name)
}

func (f *faultyFolder) Stat(name string) (fs.FileInfo, error) {
	if f.step("stat", name) {
		return nil, fault
	}
	return f.inner.Stat(name)
}

func (f *faultyFolder) ReadDir(name string) ([]fs.DirEntry, error) {
	if f.step("list", name) {
		return nil, fault
	}
	return f.inner.ReadDir(name)
}

func (f *faultyFolder) Sync(name string) error {
	if f.step("sync", name) {
		return fault
	}
	return f.inner.Sync(name)
}

func (f *faultyFolder) Close() error { return f.inner.Close() }

// faultyFile is a file of a faultyFolder: its writes and syncs are steps too.
type faultyFile struct {
	file
	folder *faultyFolder
	name   string
}

func (f faultyFile) Write(data []byte) (int, error) {
	if f.folder.step("write", f.name) {
		half, _ := f.file.Write(data[:len(data)/2])
		return half, fault
	}
	return f.file.Write(data)
}

func (f faultyFile) Sync() error {
	if f.folder.step("fsync", f.name) {
		return fault
	}
	return f.file.Sync()
}

// openFaulty opens a Disk on dir through a faultyFolder, closed when the test ends.
func openFaulty(t *testing.T, dir string) (*Disk, *faultyFolder) {
	t.Helper()
	if err := os.MkdirAll(dir, 0o700); err != nil {
		t.Fatal(err)
	}
	root, err := os.OpenRoot(dir)
	if err != nil {
		t.Fatal(err)
	}
	faulty := &faultyFolder{inner: rootFolder{root}}
	disk, err := openFolder(faulty)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = disk.Close() })
	faulty.steps = nil
	return disk, faulty
}

// sumOf is data's SHA-256, as 64 lowercase hex digits.
func sumOf(data []byte) string {
	sum := sha256.Sum256(data)
	return hex.EncodeToString(sum[:])
}

// TestACrashAtEachStepOfAnUploadLeavesTheBlobWholeOrNotThere: a write, a sync, a folder made, the rename or a sync
// of a folder that fails, or the server stopping there, leaves no blob, or the blob whole, never a part of it; and
// the store opened again holds no upload's file.
func TestACrashAtEachStepOfAnUploadLeavesTheBlobWholeOrNotThere(t *testing.T) {
	data := []byte("the bytes of a photo, whole")
	hash := sumOf(data)
	upload := uploads + "/1"
	tests := []struct {
		failAt  string
		crash   bool
		inPlace bool // whether the blob is in place after the fault
	}{
		{failAt: "write " + upload},
		{failAt: "write " + upload, crash: true},
		{failAt: "fsync " + upload},
		{failAt: "fsync " + upload, crash: true},
		{failAt: "mkdir " + hash[0:2]},
		{failAt: "mkdir " + hash[0:2], crash: true},
		{failAt: "mkdir " + shard(hash)},
		{failAt: "mkdir " + shard(hash), crash: true},
		{failAt: "rename " + path(hash)},
		{failAt: "rename " + path(hash), crash: true},
		{failAt: "sync " + shard(hash), inPlace: true},
		{failAt: "sync " + shard(hash), crash: true, inPlace: true},
		{failAt: "sync " + hash[0:2], inPlace: true},
		{failAt: "sync .", crash: true, inPlace: true},
	}
	for _, test := range tests {
		name := test.failAt
		if test.crash {
			name += ", then a crash"
		}
		t.Run(name, func(t *testing.T) {
			dir := filepath.Join(t.TempDir(), "blobs")
			disk, faulty := openFaulty(t, dir)
			faulty.failAt, faulty.crash = test.failAt, test.crash
			written, err := disk.Create()
			if err != nil {
				t.Fatal(err)
			}
			_, writeErr := written.Write(data)
			commitErr := written.Commit(hash)
			discardErr := written.Discard()
			if !faulty.failed {
				t.Fatalf("no step failed; the steps were %q", faulty.steps)
			}
			if writeErr == nil && commitErr == nil {
				t.Errorf("the upload failed at %q, and neither Write nor Commit said so", test.failAt)
			}
			if !test.crash && !test.inPlace && discardErr != nil {
				t.Errorf("Discard after the fault: %v", discardErr)
			}

			again := openDisk(t, dir)
			blob, err := again.Open(hash)
			switch {
			case test.inPlace && err != nil:
				t.Fatalf("Open of a blob in place: %v", err)
			case test.inPlace:
				defer blob.Close()
				if got, err := io.ReadAll(blob); err != nil || string(got) != string(data) {
					t.Fatalf("the blob reads %q, %v; want it whole", got, err)
				}
			case !errors.Is(err, fs.ErrNotExist):
				if blob != nil {
					_ = blob.Close()
				}
				t.Fatalf("Open of a blob the fault stopped: %v, want fs.ErrNotExist", err)
			}
			entries, err := os.ReadDir(filepath.Join(dir, uploads))
			if err != nil || len(entries) != 0 {
				t.Fatalf("the uploads folder holds %v, %v after the store opened again", entries, err)
			}
		})
	}
}

// put writes data to a new upload of disk and commits it under its hash, and returns Commit's error.
func put(t *testing.T, disk *Disk, data []byte) error {
	t.Helper()
	written, err := disk.Create()
	if err != nil {
		t.Fatal(err)
	}
	defer written.Discard()
	if _, err := written.Write(data); err != nil {
		t.Fatal(err)
	}
	return written.Commit(sumOf(data))
}

// TestACommitSyncsEveryFolderOnTheBlobsPath: once the file is renamed into place, Commit syncs its shard, the
// shard's folder and the store's folder, whoever made them, so the blob outlasts a crash when Commit returns, even
// when another commit made its folders and hadn't synced them yet, or failed before it did.
func TestACommitSyncsEveryFolderOnTheBlobsPath(t *testing.T) {
	data := []byte("a photo")
	hash := sumOf(data)
	before := []byte("a photo before it")
	for n := 0; sumOf(before)[0:2] != hash[0:2]; n++ {
		before = []byte("a photo before it, " + strconv.Itoa(n))
	}
	tests := []struct {
		name   string
		before func(t *testing.T, disk *Disk, faulty *faultyFolder)
	}{
		{"in folders it makes", func(*testing.T, *Disk, *faultyFolder) {}},
		{"in a folder another commit made", func(t *testing.T, disk *Disk, _ *faultyFolder) {
			if err := put(t, disk, before); err != nil {
				t.Fatal(err)
			}
		}},
		{"in a folder whose commit failed to sync the store's folder", func(t *testing.T, disk *Disk,
			faulty *faultyFolder) {
			faulty.failAt = "sync ."
			if err := put(t, disk, before); !errors.Is(err, fault) {
				t.Fatalf("Commit with the store's folder failing to sync: %v, want the fault", err)
			}
			faulty.failAt = ""
		}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			disk, faulty := openFaulty(t, t.TempDir())
			test.before(t, disk, faulty)
			faulty.steps = nil
			if err := put(t, disk, data); err != nil {
				t.Fatal(err)
			}
			var synced []string
			for _, step := range faulty.steps {
				if folder, isSync := strings.CutPrefix(step, "sync "); isSync {
					synced = append(synced, folder)
				}
			}
			if want := []string{shard(hash), hash[0:2], "."}; !slices.Equal(synced, want) {
				t.Fatalf("Commit synced the folders %q, want %q", synced, want)
			}
		})
	}
}

// openDisk opens a Disk on dir through os.Root, closed when the test ends.
func openDisk(t *testing.T, dir string) *Disk {
	t.Helper()
	disk, err := OpenDisk(dir)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = disk.Close() })
	return disk
}

// TestAHashThatIsntOneIsRefusedBeforeAnyFileIsTouched: a name that isn't 64 lowercase hex digits, as a request that
// tries to leave the store's folder gives, is refused with nostr.NotLowercaseHex by Open, Remove and Commit before
// the store takes a step in its folder.
func TestAHashThatIsntOneIsRefusedBeforeAnyFileIsTouched(t *testing.T) {
	zeros := strings.Repeat("0", 64)
	names := []string{
		"",
		"../../../../etc/passwd",
		"../" + zeros[3:],
		"ab/cd/" + zeros[6:],
		"/" + zeros[1:],
		"..",
		".",
		uploads,
		strings.Repeat("A", 64),
		zeros[1:],
		zeros + "0",
		zeros[1:] + "\x00",
		zeros[2:] + "/.",
		zeros[1:] + "g",
	}
	disk, faulty := openFaulty(t, t.TempDir())
	written, err := disk.Create()
	if err != nil {
		t.Fatal(err)
	}
	defer written.Discard()
	faulty.steps = nil
	for _, name := range names {
		calls := map[string]func() error{
			"Open": func() error {
				blob, err := disk.Open(name)
				if blob != nil {
					_ = blob.Close()
				}
				return err
			},
			"Remove": func() error { return disk.Remove(name) },
			"Commit": func() error { return written.Commit(name) },
		}
		for _, method := range slices.Sorted(maps.Keys(calls)) {
			if err := calls[method](); !errors.Is(err, nostr.NotLowercaseHex) {
				t.Errorf("%s(%q): %v, want nostr.NotLowercaseHex", method, name, err)
			}
		}
	}
	if len(faulty.steps) != 0 {
		t.Fatalf("the store took %q in its folder for names that aren't hashes, want no step", faulty.steps)
	}
}
