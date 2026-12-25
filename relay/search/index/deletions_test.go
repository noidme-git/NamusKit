package index_test

import (
	"errors"
	"slices"
	"strconv"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/search/index"
)

// deletion is a request to delete events (NIP-09, kind 5) by author, made at made, naming events by ID in e tags and
// addresses in a tags.
func deletion(author string, made time.Time, tags ...[]string) nostr.Event {
	return nostr.Event{ID: id(999), PubKey: author, CreatedAt: made.Unix(), Kind: 5, Tags: tags}
}

// addressOf is the address of listing number n by author.
func addressOf(n int, author string) nostr.Address {
	return nostr.Address{Kind: listingKind, PubKey: author, Identifier: "item-" + strconv.Itoa(n)}
}

// address is the address of listing number n by author, as an a tag names it.
func address(n int, author string) string {
	return addressOf(n, author).String()
}

// mustDelete applies request, failing the test when the index refuses it.
func (w *world) mustDelete(request nostr.Event) {
	w.t.Helper()
	if err := w.index.Delete(request); err != nil {
		w.t.Fatalf("Delete: %v", err)
	}
}

func TestAnAuthorsDeletionRemovesTheirOwnListingsOnly(t *testing.T) {
	w := newWorld(t)
	hour := start.Add(time.Hour)
	w.put(listing(1, "drill"))
	w.put(listing(2, "drill"))
	w.put(madeBy(listing(3, "drill"), key(2)))
	w.put(listing(4, "drill"))
	w.put(version(listing(5, "drill"), 50, start))
	w.put(version(listing(5, "drill"), 51, hour.Add(time.Hour)))
	steps := []struct {
		name    string
		request nostr.Event
		want    []int // what "drill" finds after it
	}{
		{"by ID", deletion(seller, hour, []string{"e", id(1)}), []int{2, 3, 4, 51}},
		{"another key's, by ID", deletion(key(2), hour, []string{"e", id(2)}), []int{2, 3, 4, 51}},
		{"another key's address", deletion(seller, hour, []string{"a", address(3, key(2))}), []int{2, 3, 4, 51}},
		{"by address", deletion(seller, hour, []string{"a", address(4, seller)}), []int{2, 3, 51}},
		{"an address whose version is newer", deletion(seller, hour, []string{"a", address(5, seller)}),
			[]int{2, 3, 51}},
		{"an older version's ID", deletion(seller, hour, []string{"e", id(50)}), []int{2, 3, 51}},
		{"values that name nothing", deletion(seller, hour, []string{"e", "1"}, []string{"a", "30402:x:y"}),
			[]int{2, 3, 51}},
		{"the other key deletes its own", deletion(key(2), hour, []string{"e", id(3)}), []int{2, 51}},
	}
	for _, step := range steps {
		w.mustDelete(step.request)
		if got := w.search(text("drill")); !slices.Equal(got, step.want) {
			t.Errorf("%s: drill finds %v, want %v", step.name, got, step.want)
		}
	}
}

func TestWhatADeletionRemovedNeverComesBack(t *testing.T) {
	w := newWorld(t)
	hour := start.Add(time.Hour)
	w.mustDelete(deletion(seller, hour, []string{"e", id(1)}, []string{"a", address(2, seller)}))
	puts := []struct {
		name  string
		event nostr.Event
		want  index.Outcome
	}{
		{"a listing its author deleted before it came", listing(1, "drill"), index.Deleted},
		{"again", listing(1, "drill"), index.Unchanged},
		{"a version made before its address was deleted", version(listing(2, "drill"), 20, start), index.Unchanged},
		{"one made in the deletion's second", version(listing(2, "drill"), 21, hour), index.Unchanged},
		{"one made after it", version(listing(2, "drill"), 22, hour.Add(time.Second)), index.Added},
	}
	for _, put := range puts {
		if got := w.put(put.event); got != put.want {
			t.Errorf("%s: Put = %q, want %q", put.name, got, put.want)
		}
	}
	if got := w.search(text("drill")); !slices.Equal(got, []int{22}) {
		t.Errorf("drill finds %v, want [22]", got)
	}
}

func TestDeleteTakesOnlyARequestToDelete(t *testing.T) {
	w := newWorld(t)
	w.put(listing(1, "drill"))
	notDeletion := deletion(seller, start, []string{"e", id(1)})
	notDeletion.Kind = 1
	if err := w.index.Delete(notDeletion); !errors.Is(err, index.ErrNotDeletion) {
		t.Errorf("Delete(kind 1) = %v, want %v", err, index.ErrNotDeletion)
	}
	if got := w.search(text("drill")); !slices.Equal(got, []int{1}) {
		t.Errorf("drill finds %v, want [1]", got)
	}
}
