package journal_test

import (
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// fault is an error a test makes a step fail with.
type fault string

// Error renders the fault.
func (f fault) Error() string {
	return string(f)
}

// errFault is the error a faulty step fails with.
const errFault fault = "a fault the test made"

// faultyFiles are the system's files with a fault at one step: the step numbered failAt, counted from 1 once the
// files are armed, fails, and a write there writes half its bytes first. When crash is set, every step after it fails
// too, as if the program had stopped there, so nothing it would do to clean up happens. Every step is recorded by its
// name, failed or not.
type faultyFiles struct {
	inner   journal.Files
	armed   bool
	failAt  int
	crash   bool
	count   int
	failed  bool
	steps   []string
	written string // the path of the file a step wrote to last
}

// step counts a step, and says whether it fails.
func (f *faultyFiles) step(name string) bool {
	if !f.armed {
		return false
	}
	f.count++
	f.steps = append(f.steps, name)
	if f.failed && f.crash || f.count == f.failAt {
		f.failed = true
		return true
	}
	return false
}

func (f *faultyFiles) OpenFile(path string, flag int, mode fs.FileMode) (journal.File, error) {
	if f.step("open " + filepath.Base(path)) {
		return nil, errFault
	}
	file, err := f.inner.OpenFile(path, flag, mode)
	if err != nil {
		return nil, err
	}
	return &faultyFile{File: file, files: f, name: filepath.Base(path)}, nil
}

func (f *faultyFiles) Rename(from, to string) error {
	if f.step("rename") {
		return errFault
	}
	return f.inner.Rename(from, to)
}

func (f *faultyFiles) Remove(path string) error {
	if f.step("remove " + filepath.Base(path)) {
		return errFault
	}
	return f.inner.Remove(path)
}

func (f *faultyFiles) SyncDir(dir string) error {
	if f.step("sync folder") {
		return errFault
	}
	return f.inner.SyncDir(dir)
}

// faultyFile is a file of faultyFiles.
type faultyFile struct {
	journal.File
	files *faultyFiles
	name  string
}

func (f *faultyFile) Write(b []byte) (int, error) {
	if f.files.step("write " + f.name) {
		n, _ := f.File.Write(b[:len(b)/2])
		return n, errFault
	}
	return f.File.Write(b)
}

func (f *faultyFile) Sync() error {
	if f.files.step("sync " + f.name) {
		return errFault
	}
	return f.File.Sync()
}

func (f *faultyFile) Truncate(size int64) error {
	if f.files.step("truncate " + f.name) {
		return errFault
	}
	return f.File.Truncate(size)
}

func (f *faultyFile) Close() error {
	if f.files.step("close " + f.name) {
		f.File.Close()
		return errFault
	}
	return f.File.Close()
}

// appendRaw adds bytes at the end of the file at path, as a crash in the middle of a write leaves them.
func appendRaw(t *testing.T, path, text string) {
	t.Helper()
	file, err := os.OpenFile(path, os.O_WRONLY|os.O_APPEND, 0)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := file.WriteString(text); err != nil {
		t.Fatal(err)
	}
	file.Close()
}

func TestATornLastLineIsDroppedAndLogged(t *testing.T) {
	tests := []struct {
		name, tail string
	}{
		{"half a record", `{"n":3,"text":"secret wor`},
		{"a whole record without its newline", `{"n":3}`},
		{"zeros a crash left", "\x00\x00\x00\x00"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			dir := t.TempDir()
			j := open(t, options(dir))
			for _, r := range numbered(2) {
				if err := j.Append(r); err != nil {
					t.Fatal(err)
				}
			}
			j.Close()
			appendRaw(t, filepath.Join(dir, "state"), test.tail)
			if file, err := os.ReadFile(filepath.Join(dir, "state")); err == nil {
				testkit.CheckSeeds(t, "FuzzReplay", file)
			}

			var logged []string
			o := options(dir)
			o.Log = func(line string) { logged = append(logged, line) }
			j = open(t, o)
			if len(logged) != 1 || !strings.Contains(logged[0], "state") ||
				!strings.Contains(logged[0], "torn") {
				t.Errorf("logged %q, want one line about the torn last line of state", logged)
			}
			for _, line := range logged {
				if strings.Contains(line, test.tail) || strings.Contains(line, "secret") {
					t.Errorf("the log %q quotes the torn line", line)
				}
			}
			if got := replayed(t, j); !slices.Equal(got, numbered(2)) {
				t.Errorf("replayed %v, want the two whole records", got)
			}
			if err := j.Append(record{N: 3}); err != nil {
				t.Fatal(err)
			}
			j.Close()

			logged = nil
			j = open(t, o)
			defer j.Close()
			if got := replayed(t, j); !slices.Equal(got, numbered(3)) {
				t.Errorf("after an append, replayed %v, want three whole records", got)
			}
			if len(logged) != 0 {
				t.Errorf("a journal with no torn line logged %q", logged)
			}
		})
	}
}

// compactionSteps are the steps a compaction takes through its files, in order, as faultyFiles name them.
func compactionSteps(t *testing.T) []string {
	t.Helper()
	dir := t.TempDir()
	open(t, options(dir)).Close()
	files := &faultyFiles{inner: journal.SystemFiles()}
	o := options(dir)
	o.Files = files
	j := open(t, o)
	defer j.Close()
	files.armed = true
	if err := j.Compact(slices.Values(numbered(1))); err != nil {
		t.Fatal(err)
	}
	return files.steps
}

func TestCompactLeavesTheLastWholeStateAtEachStep(t *testing.T) {
	before := numbered(4)
	snapshot := []record{{N: 10}, {N: 20}}
	steps := compactionSteps(t)
	renamed := slices.Index(steps, "rename")
	if renamed < 0 || !slices.Contains(steps, "sync state.new") || !slices.Contains(steps, "sync folder") {
		t.Fatalf("a compaction's steps %q don't write, sync and rename a file and sync the folder", steps)
	}
	for _, crash := range []bool{false, true} {
		for at, step := range steps {
			name := step + ", failing"
			if crash {
				name = step + ", crashing"
			}
			t.Run(name, func(t *testing.T) {
				dir := t.TempDir()
				j := open(t, options(dir))
				for _, r := range before {
					if err := j.Append(r); err != nil {
						t.Fatal(err)
					}
				}
				j.Close()

				files := &faultyFiles{inner: journal.SystemFiles(), failAt: at + 1, crash: crash}
				o := options(dir)
				o.Files = files
				j = open(t, o)
				files.armed = true
				err := j.Compact(slices.Values(snapshot))
				if !errors.Is(err, errFault) && !strings.HasPrefix(step, "close") {
					t.Errorf("Compact: %v, want the fault", err)
				}
				want := before
				if at > renamed {
					want = snapshot
				}
				if !crash {
					// The journal goes on from the state the compaction left.
					if err := j.Append(record{N: 99}); err != nil {
						t.Fatalf("Append after the compaction: %v", err)
					}
					want = append(slices.Clone(want), record{N: 99})
				}
				j.Close()

				j = open(t, options(dir))
				defer j.Close()
				if got := replayed(t, j); !slices.Equal(got, want) {
					t.Errorf("replayed %v, want %v", got, want)
				}
				if _, err := os.Stat(filepath.Join(dir, "state.new")); !errors.Is(err, fs.ErrNotExist) {
					t.Errorf("a compaction's copy is left beside the journal after it opened again: %v", err)
				}
			})
		}
	}
}

func TestAFailedAppendLeavesNothingBehind(t *testing.T) {
	tests := []struct {
		name  string
		fails []string // the steps of the failed append, and of the next, that fail
	}{
		{"a write cut short", []string{"write state"}},
		{"a sync that fails", []string{"sync state"}},
		{"a write cut short that can't be cut back at once", []string{"write state", "truncate state"}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			dir := t.TempDir()
			j := open(t, options(dir))
			if err := j.Append(record{N: 1}); err != nil {
				t.Fatal(err)
			}
			j.Close()
			files := &failingSteps{inner: journal.SystemFiles(), fails: test.fails, armed: true}
			o := options(dir)
			o.Files = files
			j = open(t, o)
			if err := j.Append(record{N: 2, Text: "kept nowhere"}); !errors.Is(err, errFault) {
				t.Fatalf("Append: %v, want the fault", err)
			}
			for len(files.fails) > 0 {
				if err := j.Append(record{N: 3}); !errors.Is(err, errFault) {
					t.Fatalf("Append while a fault waits: %v, want the fault", err)
				}
			}
			if err := j.Append(record{N: 3}); err != nil {
				t.Fatalf("Append after the faults: %v", err)
			}
			want := []record{{N: 1}, {N: 3}}
			if got := replayed(t, j); !slices.Equal(got, want) {
				t.Errorf("replayed %v, want %v", got, want)
			}
			j.Close()
			j = open(t, options(dir))
			defer j.Close()
			if got := replayed(t, j); !slices.Equal(got, want) {
				t.Errorf("after reopening, replayed %v, want %v", got, want)
			}
		})
	}
}

// failingSteps are the system's files with faults at named steps: once armed, the first step of each name in fails
// fails, and is taken off the list; a write there writes half its bytes first.
type failingSteps struct {
	inner journal.Files
	armed bool
	fails []string
}

func (f *failingSteps) OpenFile(path string, flag int, mode fs.FileMode) (journal.File, error) {
	file, err := f.inner.OpenFile(path, flag, mode)
	if err != nil {
		return nil, err
	}
	return &failingFile{File: file, files: f, name: filepath.Base(path)}, nil
}

func (f *failingSteps) Rename(from, to string) error { return f.inner.Rename(from, to) }

func (f *failingSteps) Remove(path string) error { return f.inner.Remove(path) }

func (f *failingSteps) SyncDir(dir string) error { return f.inner.SyncDir(dir) }

// fail says whether the step of that name fails, taking it off the list when it does.
func (f *failingSteps) fail(step string) bool {
	if at := slices.Index(f.fails, step); f.armed && at >= 0 {
		f.fails = slices.Delete(f.fails, at, at+1)
		return true
	}
	return false
}

// failingFile is a file of failingSteps.
type failingFile struct {
	journal.File
	files *failingSteps
	name  string
}

func (f *failingFile) Write(b []byte) (int, error) {
	if f.files.fail("write " + f.name) {
		n, _ := f.File.Write(b[:len(b)/2])
		return n, errFault
	}
	return f.File.Write(b)
}

func (f *failingFile) Sync() error {
	if f.files.fail("sync " + f.name) {
		return errFault
	}
	return f.File.Sync()
}

func (f *failingFile) Truncate(size int64) error {
	if f.files.fail("truncate " + f.name) {
		return errFault
	}
	return f.File.Truncate(size)
}
