package watchstore_test

import (
	"bytes"
	"encoding/base64"
	"encoding/hex"
	"fmt"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/nip99"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/watch"
	"github.com/noidme-git/NamusKit/relay/watchstore"
)

// distinctive is a watch whose every value is one no file or log line could hold by chance: two cells, a topic and
// a label, for listings of kind 30402, with a pass of bytes that aren't text, ending a day after now.
func distinctive() watch.Watch {
	return watch.Watch{
		Cells:          []string{"tdr1v", "u4pru"},
		Topics:         []string{"touring-bicycles"},
		LabelNamespace: "org.example.catalogue",
		Labels:         []string{"collect-in-person"},
		Kinds:          []nostr.Kind{30402},
		QuietPeriod:    15 * time.Minute,
		Pass:           []byte{0x00, 0xff, 0x80, 0x0a, 0x5e, 0xa1, 0x33, 0xc7},
		Expires:        now.Add(24 * time.Hour),
	}
}

// forSale is a listing distinctive's watch asks for, in one of its cells, of its topic, label and kind, and the text
// of its own the listing carries beside those: what its seller wrote, where it is, its price, its photos and its
// address, each a value no file or log line could hold by chance.
func forSale(t *testing.T) (nip99.Listing, []string) {
	t.Helper()
	seller, identifier := strings.Repeat("5", 64), "blue-touring-bicycle-41"
	title, summary := "Blue touring bicycle", "Ridden twice, new tyres"
	description, location := "Selling my touring bicycle before I move; call after six", "Near the old lake gate"
	price, cell, topic, label := "48517", "tdr1vx", "sport-cycles", "colour-blue"
	photo, thumbnail := "https://photos.example/blue-bicycle.jpg", "https://photos.example/blue-bicycle-small.jpg"
	hash := strings.Repeat("9f", 32)
	amount, err := nip99.ParseAmount(price)
	if err != nil {
		t.Fatalf("ParseAmount = %v", err)
	}
	w := distinctive()
	l := nip99.Listing{
		Address:     nostr.Address{Kind: 30402, PubKey: seller, Identifier: identifier},
		Title:       title,
		Summary:     summary,
		Description: description,
		Published:   now.Add(-time.Hour),
		Location:    location,
		Price:       nip99.Price{Amount: amount, Currency: "EUR"},
		Status:      "active",
		Topics:      []string{w.Topics[0], topic},
		Cells:       []string{"tdr", "tdr1", w.Cells[0], cell},
		Namespaces:  []string{w.LabelNamespace},
		Labels: []nip99.Label{
			{Value: w.Labels[0], Namespace: w.LabelNamespace},
			{Value: label, Namespace: w.LabelNamespace},
		},
		Images: []nip99.Image{{URL: photo, Tag: "imeta", Hash: hash, Alternates: []string{thumbnail}}},
	}
	return l, []string{seller, identifier, title, summary, description, location, price, cell, topic, label, photo,
		thumbnail, hash}
}

// filesHolding is the names of the files in dir, the store's folder, that hold value.
func filesHolding(t *testing.T, dir, value string) []string {
	t.Helper()
	entries, err := os.ReadDir(dir)
	if err != nil {
		t.Fatal(err)
	}
	var names []string
	for _, entry := range entries {
		data, err := os.ReadFile(filepath.Join(dir, entry.Name()))
		if err != nil {
			t.Fatal(err)
		}
		if bytes.Contains(data, []byte(value)) {
			names = append(names, entry.Name())
		}
	}
	return names
}

// keepsNone checks that no file in dir, the store's folder, holds any of text, by the step named.
func keepsNone(t *testing.T, dir string, text []string, step string) {
	t.Helper()
	for _, value := range text {
		for _, name := range filesHolding(t, dir, value) {
			t.Errorf("%s: %s holds %q", step, name, value)
		}
	}
}

// keepsAll checks that some file in dir, the store's folder, holds each of text, by the step named, so a later
// keepsNone of text shows they left it.
func keepsAll(t *testing.T, dir string, text []string, step string) {
	t.Helper()
	for _, value := range text {
		if len(filesHolding(t, dir, value)) == 0 {
			t.Fatalf("%s: no file holds %q", step, value)
		}
	}
}

// The store keeps no listing's text: nothing of a listing it matches, neither what its seller wrote nor its place,
// price, photos or address, reaches the store's folder, as the watch is put, its journal compacted from what the
// store holds, and the store opened again.
func TestTheStoreKeepsNoListingText(t *testing.T) {
	dir, clock := t.TempDir(), testkit.NewManualClock(now)
	l, text := forSale(t)
	key, w := watch.Key{Owner: alice, ID: "weekend-rides"}, distinctive()

	store := open(t, dir, clock)
	put(t, store, key, w)
	matching(t, store, l, key.ID)
	keepsNone(t, dir, text, "matched")

	for range 100 { // enough changes for the store to compact its journal from the watches it holds
		put(t, store, key, w)
	}
	keepsNone(t, dir, text, "compacted")
	if err := store.Close(); err != nil {
		t.Fatalf("Close = %v", err)
	}

	again := open(t, dir, clock)
	matching(t, again, l, key.ID)
	put(t, again, key, w)
	keepsNone(t, dir, text, "opened again")
}

// gone is a watch of bob's whose every value differs from distinctive's, and is one no file could hold by chance, and
// those values as the store's journal writes them: its owner, ID, cells, topics, label namespace, labels and pass.
func gone() (watch.Key, watch.Watch, []string) {
	key := watch.Key{Owner: bob, ID: "commute-bikes"}
	w := watch.Watch{
		Cells:          []string{"9q8yyk", "dr5ruj"},
		Topics:         []string{"folding-bicycles"},
		LabelNamespace: "org.example.gone-catalogue",
		Labels:         []string{"cash-only-please"},
		Kinds:          []nostr.Kind{30402},
		QuietPeriod:    15 * time.Minute,
		Pass:           []byte{0x13, 0x37, 0xc0, 0xde, 0xfa, 0xce, 0xb0, 0x0c},
		Expires:        now.Add(time.Hour),
	}
	values := []string{key.Owner, key.ID, w.LabelNamespace, base64.StdEncoding.EncodeToString(w.Pass)}
	values = append(values, w.Cells...)
	values = append(values, w.Topics...)
	values = append(values, w.Labels...)
	return key, w, values
}

// A watch deleted or ended leaves the store's folder within one Expire, or as the store closes, even in a quiet store
// whose journal is far from long, and when the store opens again on a journal that still holds it: neither its owner,
// ID, cells, topics, labels nor pass stays on disk, nor the line that recorded its last alert. The watch the store
// keeps stays, and is there when the store opens again.
func TestAGoneWatchLeavesTheFolder(t *testing.T) {
	tests := []struct {
		name string
		goes func(t *testing.T, store *watchstore.Store, dir string, clock *testkit.ManualClock) *watchstore.Store
	}{
		{"deleted", func(t *testing.T, store *watchstore.Store, _ string, _ *testkit.ManualClock) *watchstore.Store {
			key, _, _ := gone()
			if err := store.Delete(key); err != nil {
				t.Fatalf("Delete = %v", err)
			}
			return store
		}},
		{"ended", func(_ *testing.T, store *watchstore.Store, _ string, clock *testkit.ManualClock) *watchstore.Store {
			clock.Advance(time.Hour)
			return store
		}},
		{"deleted, then the store closed and opened again", func(t *testing.T, store *watchstore.Store, dir string,
			clock *testkit.ManualClock) *watchstore.Store {
			key, _, values := gone()
			if err := store.Delete(key); err != nil {
				t.Fatalf("Delete = %v", err)
			}
			if err := store.Close(); err != nil {
				t.Fatalf("Close = %v", err)
			}
			keepsNone(t, dir, values, "closed after it went")
			return open(t, dir, clock)
		}},
		{"ended while the store was closed", func(t *testing.T, store *watchstore.Store, dir string,
			clock *testkit.ManualClock) *watchstore.Store {
			if err := store.Close(); err != nil {
				t.Fatalf("Close = %v", err)
			}
			clock.Advance(time.Hour)
			return open(t, dir, clock)
		}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			dir, clock := t.TempDir(), testkit.NewManualClock(now)
			kept, w := watch.Key{Owner: alice, ID: "weekend-rides"}, distinctive()
			goneKey, goneWatch, goneValues := gone()
			store := open(t, dir, clock)
			put(t, store, kept, w)
			put(t, store, goneKey, goneWatch)
			if err := store.Alerted(goneKey, clock.Now()); err != nil { // a line of its own naming the watch
				t.Fatalf("Alerted = %v", err)
			}
			keepsAll(t, dir, goneValues, "put")

			store = test.goes(t, store, dir, clock)
			store.Expire()
			keepsNone(t, dir, goneValues, "one Expire after it went")
			holds(t, store, kept, &w)
			if err := store.Close(); err != nil {
				t.Fatalf("Close = %v", err)
			}
			holds(t, open(t, dir, clock), kept, &w)
		})
	}
}

// Every line the store logs, its own and its journal's, gives counts and names the journal: never a watch's owner,
// ID, cells, topics, labels or pass, in any form a line could print it, nor a listing's text. Here the store opens
// on a journal whose last line, which held a watch, a crash cut short, then puts, matches, deletes and drops the
// watches that end while each compaction fails, as on a full disk.
func TestTheStoreLogsCountsOnly(t *testing.T) {
	dir, clock := t.TempDir(), testkit.NewManualClock(now)
	l, text := forSale(t)
	mine, theirs := watch.Key{Owner: alice, ID: "weekend-rides"}, watch.Key{Owner: bob, ID: "commute-bikes"}
	w, ending := distinctive(), distinctive()
	ending.Expires = now.Add(time.Hour)

	// A new journal is put in place by a rename, which fails below, so it's made first.
	store := open(t, dir, clock)
	put(t, store, mine, w)
	if err := store.Close(); err != nil {
		t.Fatalf("Close = %v", err)
	}
	torn := fmt.Sprintf(`{"owner":%q,"id":%q,"watch":{"cells":["tdr1v","u4pru"],"topics":["touring-bicycles"`,
		alice, mine.ID)
	file, err := os.OpenFile(filepath.Join(dir, "watches"), os.O_WRONLY|os.O_APPEND, 0)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := file.WriteString(torn); err != nil {
		t.Fatal(err)
	}
	if err := file.Close(); err != nil {
		t.Fatal(err)
	}

	var lines []string
	store, err = watchstore.Open(watchstore.Options{
		Dir: dir, Name: "watches", Limits: watchstore.DefaultLimits(), Now: clock.Now,
		Files: failingRenames{journal.SystemFiles()}, Log: func(line string) { lines = append(lines, line) },
	})
	if err != nil {
		t.Fatalf("Open = %v", err)
	}
	t.Cleanup(func() { store.Close() })
	if len(lines) == 0 {
		t.Error("no line logged for the torn last line")
	}
	opened := len(lines)
	put(t, store, theirs, ending)
	for range 100 {
		put(t, store, mine, w)
	}
	if len(lines) == opened {
		t.Error("no line logged for the compactions that failed")
	}
	if got, want := store.Matching(l), []watch.Key{mine, theirs}; !reflect.DeepEqual(got, want) {
		t.Errorf("Matching = %v, want %v", got, want)
	}
	if err := store.Delete(mine); err != nil {
		t.Fatalf("Delete = %v", err)
	}
	clock.Advance(time.Hour)
	if got, want := store.Expire(), []watch.Key{theirs}; !reflect.DeepEqual(got, want) {
		t.Errorf("Expire() = %v, want %v", got, want)
	}
	if err := store.Close(); err != nil {
		t.Fatalf("Close = %v", err)
	}

	private := []string{alice, bob, mine.ID, theirs.ID, w.LabelNamespace}
	private = append(private, string(w.Pass), fmt.Sprint(w.Pass), hex.EncodeToString(w.Pass),
		base64.StdEncoding.EncodeToString(w.Pass), base64.RawURLEncoding.EncodeToString(w.Pass))
	private = append(private, w.Cells...)
	private = append(private, w.Topics...)
	private = append(private, w.Labels...)
	private = append(private, text...)
	for _, line := range lines {
		for _, value := range private {
			if strings.Contains(line, value) {
				t.Errorf("a log line holds %q: %q", value, line)
			}
		}
	}
}
