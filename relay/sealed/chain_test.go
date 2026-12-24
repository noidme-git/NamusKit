package sealed_test

import (
	"errors"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/sealed"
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

func TestOpenRefusesAnIndexEditedByHand(t *testing.T) {
	// Each edit is to the index of a store that put an object, read it, and put another: the header, then a put, a
	// read and a put.
	tests := []struct {
		name string
		edit func(lines []string) []string
	}{
		{"a retention made longer", func(lines []string) []string {
			lines[1] = strings.Replace(lines[1], `"until":`, `"until":9`, 1)
			return lines
		}},
		{"who read it changed", func(lines []string) []string {
			lines[2] = strings.Replace(lines[2], string(moderator), "staff:someone-else", 1)
			return lines
		}},
		{"the read removed", func(lines []string) []string {
			return slices.Delete(lines, 2, 3)
		}},
		{"the read and the second put swapped", func(lines []string) []string {
			lines[2], lines[3] = lines[3], lines[2]
			return lines
		}},
		{"the first put removed", func(lines []string) []string {
			return slices.Delete(lines, 1, 2)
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
			if len(lines) != 4 {
				t.Fatalf("the index has %d lines; want 4", len(lines))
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
