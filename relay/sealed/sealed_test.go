package sealed_test

import (
	"bytes"
	"crypto/rand"
	"encoding/hex"
	"errors"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/keyfile"
	"github.com/noidme-git/NamusKit/relay/sealed"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// start is when every test's clock starts.
var start = time.Date(2026, time.March, 1, 9, 30, 0, 0, time.UTC)

// day is a day on the clock.
const day = 24 * time.Hour

// The kinds the tests keep: case material, which the store opens, and material kept for the law, which it can't.
const (
	proof        = "proof"
	registration = "registration"
)

// keyFor writes 32 random bytes, as the 64 hex digits and newline a key file holds, to a file only its owner may
// read, and loads it as an instance's secret. It returns the key and its bytes.
func keyFor(t *testing.T) (keyfile.Key, []byte) {
	t.Helper()
	raw := make([]byte, 32)
	rand.Read(raw)
	return keyHolding(t, raw), raw
}

// keyHolding writes raw, as the 64 hex digits and newline a key file holds, to a file only its owner may read, and
// loads it as an instance's secret.
func keyHolding(t *testing.T, raw []byte) keyfile.Key {
	t.Helper()
	return keyText(t, []byte(hex.EncodeToString(raw)+"\n"))
}

// keyText writes text, as it is, to a file only its owner may read, and loads it as an instance's secret.
func keyText(t *testing.T, text []byte) keyfile.Key {
	t.Helper()
	path := filepath.Join(testkit.TempDir(t, nil), "key")
	if err := os.WriteFile(path, text, 0o600); err != nil {
		t.Fatal(err)
	}
	var secret config.Secret
	if err := secret.UnmarshalText([]byte("#secret:key")); err != nil {
		t.Fatal(err)
	}
	key, err := keyfile.Load(config.Scope{Secrets: map[string]string{"key": path}}, secret)
	if err != nil {
		t.Fatal(err)
	}
	return key
}

// fixture is a store's folder, its master key and its clock, which the store opens with options.
type fixture struct {
	dir    string
	master keyfile.Key
	clock  *testkit.ManualClock
}

// newFixture is an empty folder, a new master key and a clock at start.
func newFixture(t *testing.T) *fixture {
	t.Helper()
	master, _ := keyFor(t)
	return &fixture{dir: testkit.TempDir(t, nil), master: master, clock: testkit.NewManualClock(start)}
}

// options keep proofs, online, for 30 days.
func (f *fixture) options() sealed.Options {
	return sealed.Options{
		Dir:       f.dir,
		Kinds:     []sealed.Kind{{Name: proof, Class: sealed.Online, Retention: 30 * day}},
		MasterKey: f.master,
		Now:       f.clock.Now,
	}
}

// open opens the store with o, failing the test when it can't, and closes it when the test ends.
func open(t *testing.T, o sealed.Options) *sealed.Store {
	t.Helper()
	store, err := sealed.Open(o)
	if err != nil {
		t.Fatalf("Open: %v", err)
	}
	t.Cleanup(func() { store.Close() })
	return store
}

// put puts data of a kind, failing the test when it can't.
func put(t *testing.T, store *sealed.Store, kind string, data []byte) sealed.Ref {
	t.Helper()
	ref, err := store.Put(kind, data)
	if err != nil {
		t.Fatalf("Put: %v", err)
	}
	return ref
}

// The actor and the reason the tests read and hold by.
const (
	moderator = sealed.Actor("staff:mod-7")
	forCase   = "case:K7Q2M9XW3A"
)

// folderHolds reports whether a file under dir holds data.
func folderHolds(t *testing.T, dir string, data []byte) bool {
	t.Helper()
	found := false
	err := filepath.WalkDir(dir, func(path string, entry os.DirEntry, err error) error {
		if err != nil || entry.IsDir() {
			return err
		}
		contents, err := os.ReadFile(path)
		found = found || bytes.Contains(contents, data)
		return err
	})
	if err != nil {
		t.Fatal(err)
	}
	return found
}

func TestPutAndGetGiveBackWhatWasPut(t *testing.T) {
	f := newFixture(t)
	store := open(t, f.options())
	contact := []byte("reach me at the made-up address 0000")
	ref := put(t, store, proof, contact)
	got, err := store.Get(ref, moderator, forCase)
	if err != nil || !bytes.Equal(got, contact) {
		t.Fatalf("Get = %q, %v; want %q", got, err, contact)
	}
	if folderHolds(t, f.dir, contact) {
		t.Error("the store's folder holds the object's bytes as they were put")
	}
	store.Close()
	reopened := open(t, f.options())
	if got, err := reopened.Get(ref, moderator, forCase); err != nil || !bytes.Equal(got, contact) {
		t.Errorf("Get after Open again = %q, %v; want %q", got, err, contact)
	}
}

func TestSweepShredsAnObjectAtItsRetentionDate(t *testing.T) {
	tests := []struct {
		name      string
		after     time.Duration
		reopen    bool
		shredded  bool
		wantSwept int
	}{
		{"a second before the date", 30*day - time.Second, false, false, 0},
		{"at the date", 30 * day, false, true, 1},
		{"after the date", 31 * day, false, true, 1},
		{"at the date, after Open again", 30 * day, true, true, 1},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			f := newFixture(t)
			store := open(t, f.options())
			ref := put(t, store, proof, []byte("a photo's bytes"))
			f.clock.Advance(test.after)
			if test.reopen {
				store.Close()
				store = open(t, f.options())
			}
			swept, err := store.Sweep()
			if err != nil || len(swept) != test.wantSwept {
				t.Fatalf("Sweep = %v, %v; want %d refs", swept, err, test.wantSwept)
			}
			if test.wantSwept == 1 && swept[0] != ref {
				t.Errorf("Sweep shredded %v; want %v", swept, ref)
			}
			_, err = store.Get(ref, moderator, forCase)
			if test.shredded != errors.Is(err, sealed.ErrShredded) {
				t.Errorf("Get after Sweep: %v; shredded %v", err, test.shredded)
			}
			if again, err := store.Sweep(); err != nil || len(again) != 0 {
				t.Errorf("a second Sweep = %v, %v; want none", again, err)
			}
		})
	}
}

func TestSweepLeavesNoneOfTheFilesPutAdded(t *testing.T) {
	f := newFixture(t)
	store := open(t, f.options())
	before := files(t, f.dir)
	ref := put(t, store, proof, []byte("a photo's bytes"))
	var added []string
	for path := range files(t, f.dir) {
		if !before[path] {
			added = append(added, path)
		}
	}
	if len(added) == 0 {
		t.Fatal("Put added no file to the store's folder")
	}
	f.clock.Advance(30 * day)
	if swept, err := store.Sweep(); err != nil || len(swept) != 1 || swept[0] != ref {
		t.Fatalf("Sweep = %v, %v; want %v", swept, err, ref)
	}
	after := files(t, f.dir)
	for _, path := range added {
		if after[path] {
			t.Errorf("after the sweep, the folder still holds %s, which Put added", path)
		}
	}
}

// files is the set of every file's path under dir.
func files(t *testing.T, dir string) map[string]bool {
	t.Helper()
	found := map[string]bool{}
	err := filepath.WalkDir(dir, func(path string, entry os.DirEntry, err error) error {
		if err == nil && !entry.IsDir() {
			found[path] = true
		}
		return err
	})
	if err != nil {
		t.Fatal(err)
	}
	return found
}
