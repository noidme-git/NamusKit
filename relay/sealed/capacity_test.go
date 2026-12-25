package sealed_test

import (
	"errors"
	"os"
	"path/filepath"
	"testing"

	"github.com/noidme-git/NamusKit/relay/sealed"
)

// TestTheStoreKeepsToItsBound: a store keeps at most MaxObjects objects, each in its index, in memory, for good, a
// shredded one's trail too: past them, Put refuses with ErrFull and writes nothing; and a store opened again counts
// what it replays.
func TestTheStoreKeepsToItsBound(t *testing.T) {
	f := newFixture(t)
	o := f.options()
	o.MaxObjects = 2
	store, err := sealed.Open(o)
	if err != nil {
		t.Fatalf("Open: %v", err)
	}
	put(t, store, proof, []byte("first"))
	put(t, store, proof, []byte("second"))
	f.clock.Advance(31 * day)
	if shredded, err := store.Sweep(); err != nil || len(shredded) != 2 {
		t.Fatalf("Sweep: %d shredded, %v; want both", len(shredded), err)
	}
	checkRefused := func(when string, store *sealed.Store) {
		t.Helper()
		index, err := os.ReadFile(filepath.Join(f.dir, "index"))
		if err != nil {
			t.Fatal(err)
		}
		if _, err := store.Put(proof, []byte("third")); !errors.Is(err, sealed.ErrFull) {
			t.Errorf("%s: a third object: %v, want ErrFull", when, err)
		}
		after, err := os.ReadFile(filepath.Join(f.dir, "index"))
		if err != nil {
			t.Fatal(err)
		}
		if len(after) != len(index) {
			t.Errorf("%s: the refusal wrote %d bytes to the index, want none", when, len(after)-len(index))
		}
		for _, folder := range []string{"objects", "keys"} {
			if entries, err := os.ReadDir(filepath.Join(f.dir, folder)); err != nil || len(entries) != 0 {
				t.Errorf("%s: %s holds %d files (%v), want none", when, folder, len(entries), err)
			}
		}
	}
	checkRefused("with two objects shredded", store)
	if err := store.Close(); err != nil {
		t.Fatal(err)
	}
	checkRefused("opened again", open(t, o))
}

// TestTheStoreTakesADefaultBound: options that give no bound take the default, which holds far more than a test's
// objects.
func TestTheStoreTakesADefaultBound(t *testing.T) {
	store := open(t, newFixture(t).options())
	for _, data := range []string{"first", "second", "third"} {
		put(t, store, proof, []byte(data))
	}
}
