package index_test

import (
	"bytes"
	"encoding/json"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/search/index"
)

// storedAs is event as a relay may have stored it: signed, and written with tabs and line breaks, as no writer of
// this module writes one, so bytes written again would differ from these.
func storedAs(t *testing.T, event nostr.Event) []byte {
	t.Helper()
	event.Sig = strings.Repeat("cd", 64)
	written, err := event.MarshalJSON()
	if err != nil {
		t.Fatal(err)
	}
	var indented bytes.Buffer
	if err := json.Indent(&indented, written, "", "\t"); err != nil {
		t.Fatal(err)
	}
	return indented.Bytes()
}

// putStored indexes the document of raw, an event's stored bytes, failing the test when the builder skips it, and
// gives what the index did.
func (w *world) putStored(raw []byte) index.Outcome {
	w.t.Helper()
	d, err := w.builder.Stored(raw)
	if err != nil {
		w.t.Fatalf("Stored: %v", err)
	}
	return w.index.Put(d)
}

func TestAPageGivesTheStoredBytesOfEachDocumentFound(t *testing.T) {
	w := newWorld(t)
	stored := map[int][]byte{}
	for n, content := range map[int]string{1: "drill", 2: "drill drill", 3: "drill drill drill"} {
		stored[n] = storedAs(t, listing(n, content))
		w.putStored(stored[n])
	}
	w.put(listing(4, "drill drill drill drill")) // a document made with no bytes
	limit := int64(3)
	page, err := w.index.Search(w.query(nostr.Filter{Search: new("drill"), Limit: &limit}))
	if err != nil {
		t.Fatal(err)
	}
	found := w.numbers(page.Scores)
	if !slices.Equal(found, []int{4, 3, 2}) {
		t.Fatalf("found %v, want [4 3 2]", found)
	}
	want := [][]byte{nil, stored[3], stored[2]}
	if len(page.Events) != len(want) {
		t.Fatalf("got %d events for %d scores", len(page.Events), len(page.Scores))
	}
	for i := range want {
		if !bytes.Equal(page.Events[i], want[i]) || (page.Events[i] == nil) != (want[i] == nil) {
			t.Errorf("event %d of listing %d:\n got %q\nwant %q", i, found[i], page.Events[i], want[i])
		}
	}
}

func TestStoredGivesTheBytesOfWhatIsHeldToRebuildFrom(t *testing.T) {
	w := newWorld(t)
	first := storedAs(t, listing(1, "drill"))
	second := storedAs(t, listing(2, "drill"))
	expiring := storedAs(t, listing(3, "drill",
		[]string{"expiration", strconv.FormatInt(start.Add(time.Hour).Unix(), 10)}))
	edited := storedAs(t, version(listing(1, "drill, two batteries"), 11, start.Add(time.Minute)))
	for _, raw := range [][]byte{first, second, expiring} {
		if outcome := w.putStored(raw); outcome != index.Added {
			t.Fatalf("got %q, want %q", outcome, index.Added)
		}
	}
	w.put(listing(4, "drill")) // a document made with no bytes, which no rebuild can make again
	if outcome := w.putStored(edited); outcome != index.Replaced {
		t.Fatalf("got %q, want %q", outcome, index.Replaced)
	}
	w.clock.Advance(2 * time.Hour)
	got := w.index.Stored()
	if want := [][]byte{second, edited}; !slices.EqualFunc(got, want, bytes.Equal) {
		t.Fatalf("Stored gave\n%q\nwant\n%q", got, want)
	}
	rebuilt := newWorld(t)
	rebuilt.clock.Advance(2 * time.Hour)
	for _, raw := range got {
		if outcome := rebuilt.putStored(raw); outcome != index.Added {
			t.Errorf("rebuilding: got %q, want %q", outcome, index.Added)
		}
	}
	if found := rebuilt.search(text("batteries")); !slices.Equal(found, []int{11}) {
		t.Errorf("the rebuilt index found %v, want [11]", found)
	}
}
