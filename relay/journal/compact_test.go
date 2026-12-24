package journal_test

import (
	"io/fs"
	"path/filepath"
	"runtime"
	"slices"
	"sync/atomic"
	"testing"

	"github.com/noidme-git/NamusKit/relay/journal"
)

// watchedFiles are the system's files, noting when a write to the file named watched begins.
type watchedFiles struct {
	journal.Files
	watched string
	began   atomic.Bool
}

func (f *watchedFiles) OpenFile(path string, flag int, mode fs.FileMode) (journal.File, error) {
	file, err := f.Files.OpenFile(path, flag, mode)
	if err != nil || filepath.Base(path) != f.watched {
		return file, err
	}
	return &watchedFile{File: file, began: &f.began}, nil
}

// watchedFile is the watched file of watchedFiles.
type watchedFile struct {
	journal.File
	began *atomic.Bool
}

func (f *watchedFile) Write(b []byte) (int, error) {
	f.began.Store(true)
	return f.File.Write(b)
}

// yieldsForAnAppend is how many times a test gives up the processor for an Append another goroutine started, before
// it takes the Append to be waiting: thousands of times what one needs to reach its write.
const yieldsForAnAppend = 10_000

func TestAnAppendWhileTheSnapshotIsReadLandsAfterIt(t *testing.T) {
	dir := t.TempDir()
	files := &watchedFiles{Files: journal.SystemFiles(), watched: "state"}
	o := options(dir)
	o.Files = files
	j := open(t, o)
	for _, r := range numbered(3) {
		if err := j.Append(r); err != nil {
			t.Fatal(err)
		}
	}
	snapshot := []record{{N: 10}, {N: 20}}
	appended := make(chan error, 1)
	read := func(yield func(record) bool) {
		go func() { appended <- j.Append(record{N: 99}) }()
		// The Append gets every chance to write while the snapshot is read, as it would if Compact let it.
		for range yieldsForAnAppend {
			if files.began.Load() {
				break
			}
			runtime.Gosched()
		}
		for _, r := range snapshot {
			if !yield(r) {
				return
			}
		}
	}
	if err := j.Compact(read); err != nil {
		t.Fatalf("Compact: %v", err)
	}
	if err := <-appended; err != nil {
		t.Fatalf("the Append while the snapshot was read: %v", err)
	}
	want := append(slices.Clone(snapshot), record{N: 99})
	if got := replayed(t, j); !slices.Equal(got, want) {
		t.Errorf("replayed %v, want the snapshot, then the record appended while it was read: %v", got, want)
	}
	j.Close()
	j = open(t, options(dir))
	defer j.Close()
	if got := replayed(t, j); !slices.Equal(got, want) {
		t.Errorf("after reopening, replayed %v, want %v", got, want)
	}
}
