package sealed_test

import (
	"errors"
	"io/fs"
	"maps"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/sealed"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// indexLines are the lines of the store's index, without their newlines, its journal's header first.
func indexLines(t *testing.T, dir string) []string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(dir, "index"))
	if err != nil {
		t.Fatal(err)
	}
	return strings.Split(strings.TrimSuffix(string(data), "\n"), "\n")
}

// writeIndex puts lines in place as the store's index, each ended by a newline.
func writeIndex(t *testing.T, dir string, lines []string) {
	t.Helper()
	text := strings.Join(lines, "\n") + "\n"
	if err := os.WriteFile(filepath.Join(dir, "index"), []byte(text), 0o600); err != nil {
		t.Fatal(err)
	}
}

// The lines of the index of a store that put an object, read it, and put another: the journal's header, the line
// that records the master key's check, a put, a read and a put.
const (
	keyLine = 1 + iota
	firstPutLine
	readLine
	secondPutLine
	linesInAll
)

func TestOpenRefusesAnIndexEditedByHand(t *testing.T) {
	tests := []struct {
		name string
		edit func(lines []string) []string
	}{
		{"a retention made longer", func(lines []string) []string {
			lines[firstPutLine] = strings.Replace(lines[firstPutLine], `"until":`, `"until":9`, 1)
			return lines
		}},
		{"who read it changed", func(lines []string) []string {
			lines[readLine] = strings.Replace(lines[readLine], string(moderator), "staff:someone-else", 1)
			return lines
		}},
		{"the read removed", func(lines []string) []string {
			return slices.Delete(lines, readLine, readLine+1)
		}},
		{"the read and the second put swapped", func(lines []string) []string {
			lines[readLine], lines[secondPutLine] = lines[secondPutLine], lines[readLine]
			return lines
		}},
		{"the first put removed", func(lines []string) []string {
			return slices.Delete(lines, firstPutLine, firstPutLine+1)
		}},
		{"the master key's line removed", func(lines []string) []string {
			return slices.Delete(lines, keyLine, keyLine+1)
		}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			f := newFixture(t)
			store := open(t, f.options())
			ref := put(t, store, proof, []byte("a photo's bytes"))
			if _, err := store.Get(ref, moderator, forCase); err != nil {
				t.Fatal(err)
			}
			put(t, store, proof, []byte("another photo's bytes"))
			store.Close()
			lines := indexLines(t, f.dir)
			if len(lines) != linesInAll {
				t.Fatalf("the index has %d lines; want %d", len(lines), linesInAll)
			}
			writeIndex(t, f.dir, test.edit(lines))
			if _, err := sealed.Open(f.options()); !errors.Is(err, sealed.ErrDamaged) {
				t.Errorf("Open: %v; want ErrDamaged", err)
			}
		})
	}
}

func TestAStoreGivesOutNoObjectWhoseFileIsntTheOnePut(t *testing.T) {
	tests := []struct {
		name string
		kind string
		read func(store *sealed.Store, ref sealed.Ref) error
	}{
		{"a record", registration, func(store *sealed.Store, ref sealed.Ref) error {
			_, err := store.Record(ref, moderator, forOrder)
			return err
		}},
		{"an online object", proof, func(store *sealed.Store, ref sealed.Ref) error {
			_, err := store.Get(ref, moderator, forCase)
			return err
		}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			f := newFixture(t)
			_, public := evidenceKey(t)
			store := open(t, withRecords(f.options(), public))
			first := put(t, store, test.kind, []byte("what was put first"))
			second := put(t, store, test.kind, []byte("what was put second"))
			objects := filepath.Join(f.dir, "objects")
			secondBytes, err := os.ReadFile(filepath.Join(objects, string(second)))
			if err != nil {
				t.Fatal(err)
			}
			if err := os.WriteFile(filepath.Join(objects, string(first)), secondBytes, 0o600); err != nil {
				t.Fatal(err)
			}
			if err := test.read(store, first); !errors.Is(err, sealed.ErrAuthentication) {
				t.Errorf("reading an object whose file holds another's: %v; want ErrAuthentication", err)
			}
			if err := test.read(store, second); err != nil {
				t.Errorf("reading the other object: %v", err)
			}
		})
	}
}

func TestOpenRefusesAFolderThatHasLostItsIndex(t *testing.T) {
	// The index is the one record of how long each object is kept and which are held. Each test puts two objects,
	// holds one, moves the index out of the folder and opens the store; then puts the index back, opens the store
	// and sweeps at the retention date.
	tests := []struct {
		name      string
		kind      string
		retention time.Duration
		read      func(store *sealed.Store, ref sealed.Ref) error
	}{
		{"online objects and their keys", proof, 30 * day, func(store *sealed.Store, ref sealed.Ref) error {
			_, err := store.Get(ref, moderator, forCase)
			return err
		}},
		{"records", registration, 180 * day, func(store *sealed.Store, ref sealed.Ref) error {
			_, err := store.Record(ref, moderator, forOrder)
			return err
		}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			f := newFixture(t)
			_, public := evidenceKey(t)
			o := withRecords(f.options(), public)
			store := open(t, o)
			held := put(t, store, test.kind, []byte("what an order needs kept"))
			other := put(t, store, test.kind, []byte("what a case needed"))
			if err := store.Hold(held, start.Add(400*day), moderator, forHold); err != nil {
				t.Fatal(err)
			}
			store.Close()
			index, aside := filepath.Join(f.dir, "index"), filepath.Join(testkit.TempDir(t, nil), "index")
			if err := os.Rename(index, aside); err != nil {
				t.Fatal(err)
			}
			before := files(t, f.dir)
			if store, err := sealed.Open(o); !errors.Is(err, sealed.ErrDamaged) || store != nil {
				t.Fatalf("Open without the index = %v, %v; want no store, ErrDamaged", store, err)
			}
			if after := files(t, f.dir); !maps.Equal(after, before) {
				t.Fatalf("Open without the index changed the folder: %d files before, %d after", len(before),
					len(after))
			}
			if err := os.Rename(aside, index); err != nil {
				t.Fatal(err)
			}
			f.clock.Advance(test.retention)
			store = open(t, o)
			if swept, err := store.Sweep(); err != nil || len(swept) != 1 || swept[0] != other {
				t.Errorf("Sweep at the retention date, with the index back = %v, %v; want %v", swept, err, other)
			}
			if err := test.read(store, held); err != nil {
				t.Errorf("reading the held object, with the index back: %v", err)
			}
		})
	}
}

func TestAFolderWithoutAnIndexOpensWhenItHoldsOnlyTheTemporaryFilesOfAWrite(t *testing.T) {
	f := newFixture(t)
	var temporaries []string
	for _, folder := range []string{"objects", "keys"} {
		if err := mkdirWithMode(filepath.Join(f.dir, folder), 0o700); err != nil {
			t.Fatal(err)
		}
		path := filepath.Join(f.dir, folder, "0123456789abcdef0123456789abcdef.new")
		if err := os.WriteFile(path, []byte("half of a write"), 0o600); err != nil {
			t.Fatal(err)
		}
		temporaries = append(temporaries, path)
	}
	open(t, f.options())
	for _, path := range temporaries {
		if _, err := os.Stat(path); !errors.Is(err, fs.ErrNotExist) {
			t.Errorf("after Open, %s: %v; want it removed", path, err)
		}
	}
}
