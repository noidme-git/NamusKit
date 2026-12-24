package sealed_test

import (
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"testing"

	"github.com/noidme-git/NamusKit/relay/sealed"
)

func TestTheStoresFilesAreItsOwnersAlone(t *testing.T) {
	f := newFixture(t)
	_, public := evidenceKey(t)
	store := open(t, withRecords(f.options(), public))
	put(t, store, proof, []byte("a photo's bytes"))
	put(t, store, registration, []byte("a key's profile event"))
	err := filepath.WalkDir(f.dir, func(path string, entry fs.DirEntry, err error) error {
		if err != nil || path == f.dir {
			return err
		}
		info, err := entry.Info()
		if err != nil {
			return err
		}
		want := fs.FileMode(0o600)
		if entry.IsDir() {
			want = 0o700
		}
		if info.Mode().Perm() != want {
			t.Errorf("%s has mode %04o; want %04o", path, info.Mode().Perm(), want)
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
}

func TestOpenRefusesAFolderOthersMayWrite(t *testing.T) {
	tests := []struct {
		name string
		make func(t *testing.T, dir string) error
	}{
		{"the store's folder, which its group may write", func(t *testing.T, dir string) error {
			return os.Chmod(dir, 0o770)
		}},
		{"the store's folder, which anyone may write", func(t *testing.T, dir string) error {
			return os.Chmod(dir, 0o703)
		}},
		{"a keys folder its group may write", func(t *testing.T, dir string) error {
			return mkdirWithMode(filepath.Join(dir, "keys"), 0o730)
		}},
		{"an objects folder anyone may write", func(t *testing.T, dir string) error {
			return mkdirWithMode(filepath.Join(dir, "objects"), 0o777)
		}},
		{"a file where the keys folder goes", func(t *testing.T, dir string) error {
			return os.WriteFile(filepath.Join(dir, "keys"), nil, 0o600)
		}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			f := newFixture(t)
			if err := test.make(t, f.dir); err != nil {
				t.Fatal(err)
			}
			if store, err := sealed.Open(f.options()); !errors.Is(err, sealed.ErrFolder) || store != nil {
				t.Errorf("Open = %v, %v; want no store, ErrFolder", store, err)
			}
		})
	}
	t.Run("a folder others may read but not write", func(t *testing.T) {
		f := newFixture(t)
		if err := os.Chmod(f.dir, 0o755); err != nil {
			t.Fatal(err)
		}
		open(t, f.options())
	})
}

// mkdirWithMode makes the folder at path with mode, whatever the process's umask.
func mkdirWithMode(path string, mode fs.FileMode) error {
	if err := os.Mkdir(path, mode); err != nil {
		return err
	}
	return os.Chmod(path, mode)
}
