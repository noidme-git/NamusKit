package removals_test

import (
	"errors"
	"strconv"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/removals"
)

// listing is the kind of the listings the tests' memories follow, and other a kind they don't.
const (
	listing nostr.Kind = 30402
	other   nostr.Kind = 30023
)

// Three authors' keys, and an event ID: values of the right shape, which no test signs with.
var (
	bob     = strings.Repeat("b", 64)
	mallory = strings.Repeat("d", 64)
	carol   = strings.Repeat("c", 64)
)

// id is the event ID n names: 64 hex digits.
func id(n int) string {
	return strings.Repeat("0", 60) + strconv.FormatInt(int64(1000+n), 10)
}

// version is the version of author's listing at d with ID id(n), made at createdAt.
func version(author, d string, n int, createdAt int64) removals.Version {
	return removals.Version{Address: nostr.Address{Kind: listing, PubKey: author, Identifier: d}, Author: author,
		ID: id(n), CreatedAt: createdAt}
}

// address is the text of author's address at d, of kind.
func address(kind nostr.Kind, author, d string) string {
	return nostr.Address{Kind: kind, PubKey: author, Identifier: d}.String()
}

// deletion is a request author makes at createdAt to delete what tags name.
func deletion(author string, createdAt int64, tags ...[]string) nostr.Event {
	return nostr.Event{ID: id(900), PubKey: author, CreatedAt: createdAt, Kind: 5, Tags: tags}
}

// newMemory makes a memory of the listings' deletions that remembers at most limit.
func newMemory(t *testing.T, limit int) *removals.Memory {
	t.Helper()
	memory, err := removals.New(removals.Options{Kinds: []nostr.Kind{listing}, Limit: limit})
	if err != nil {
		t.Fatal(err)
	}
	return memory
}

// TestADeletionRemovesOnlyItsAuthorsEvents: a request to delete events removes, as NIP-09 says, an event its e tags
// name by ID when its own author made it, and the versions made up to its created_at at an address its a tags name
// that is its author's own; another key's request removes nothing, so no key hides another's listing. What it
// removes, it removes when it comes later too; and what it gives to drop now is what it removes.
func TestADeletionRemovesOnlyItsAuthorsEvents(t *testing.T) {
	tests := []struct {
		name    string
		request nostr.Event
		removes []removals.Version
		keeps   []removals.Version
	}{
		{"an event by ID", deletion(bob, 200, []string{"e", id(1)}),
			[]removals.Version{version(bob, "lamp", 1, 100)},
			[]removals.Version{version(bob, "lamp", 2, 150), version(bob, "lamp", 2, 300)}},
		{"another key's event by ID", deletion(mallory, 200, []string{"e", id(1)}),
			nil, []removals.Version{version(bob, "lamp", 1, 100)}},
		{"an address's versions up to the request", deletion(bob, 200, []string{"a", address(listing, bob, "lamp")}),
			[]removals.Version{version(bob, "lamp", 1, 100), version(bob, "lamp", 2, 200)},
			[]removals.Version{version(bob, "lamp", 3, 201), version(bob, "chair", 4, 100)}},
		{"another key's address", deletion(mallory, 200, []string{"a", address(listing, bob, "lamp")}),
			nil, []removals.Version{version(bob, "lamp", 1, 100)}},
		{"a value that names nothing", deletion(bob, 200, []string{"e", "lamp"}, []string{"a", "lamp"}),
			nil, []removals.Version{version(bob, "lamp", 1, 100)}},
		{"an event by ID, its kind the one followed", deletion(bob, 200, []string{"e", id(1)},
			[]string{"k", strconv.Itoa(int(other))}, []string{"k", strconv.Itoa(int(listing))}),
			[]removals.Version{version(bob, "lamp", 1, 100)}, nil},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			memory := newMemory(t, 10)
			removal, err := memory.Delete(test.request)
			if err != nil {
				t.Fatal(err)
			}
			for _, v := range test.removes {
				if !removal.Removes(v) || !memory.Removes(v) {
					t.Errorf("%+v: removed now %t, and when it comes later %t, want both", v, removal.Removes(v),
						memory.Removes(v))
				}
			}
			for _, v := range test.keeps {
				if removal.Removes(v) || memory.Removes(v) {
					t.Errorf("%+v is removed, want it kept", v)
				}
			}
		})
	}
}

// TestADeletionOfWhatIsntFollowedIsntKept: a request whose a tags name another kind than those followed, or whose k
// tags name only other kinds, is about events the memory's owner never reads, so it keeps nothing of it.
func TestADeletionOfWhatIsntFollowedIsntKept(t *testing.T) {
	memory := newMemory(t, 10)
	otherVersion := removals.Version{Address: nostr.Address{Kind: other, PubKey: bob, Identifier: "post"},
		Author: bob, ID: id(1), CreatedAt: 100}
	for _, request := range []nostr.Event{
		deletion(bob, 200, []string{"a", address(other, bob, "post")}),
		deletion(bob, 200, []string{"e", id(1)}, []string{"k", strconv.Itoa(int(other))}),
	} {
		if removal, err := memory.Delete(request); err != nil || removal.Removes(otherVersion) ||
			removal.Removes(version(bob, "lamp", 1, 100)) {
			t.Errorf("a deletion of what isn't followed removes %t (%v), want nothing", removal.Removes(otherVersion),
				err)
		}
	}
	if memory.Removes(otherVersion) || memory.Removes(version(bob, "lamp", 1, 100)) {
		t.Error("the memory keeps a deletion of what isn't followed")
	}
}

// TestALaterDeletionOfAnAddressReachesFurther: an address's versions stay removed up to the latest created_at a
// request to delete them gave; an earlier request takes nothing back.
func TestALaterDeletionOfAnAddressReachesFurther(t *testing.T) {
	memory := newMemory(t, 10)
	lamp := []string{"a", address(listing, bob, "lamp")}
	for _, at := range []int64{200, 300, 100} {
		if _, err := memory.Delete(deletion(bob, at, lamp)); err != nil {
			t.Fatal(err)
		}
	}
	if !memory.Removes(version(bob, "lamp", 1, 300)) || memory.Removes(version(bob, "lamp", 2, 301)) {
		t.Error("the address's versions aren't removed up to the latest request's created_at, 300")
	}
}

// TestAnEvictionRemovesWhatItNamesWhoeverMadeIt: an eviction removes the events it names by ID, every version at an
// address it names, made at any time, and every event by a key it names, whoever made them; a blob's hash names
// nothing here. One Validate refuses is refused, and kept for nothing.
func TestAnEvictionRemovesWhatItNamesWhoeverMadeIt(t *testing.T) {
	memory := newMemory(t, 10)
	removal, err := memory.Evict(contract.Eviction{IDs: []string{id(1)},
		Addresses: []string{address(listing, bob, "chair")}, Keys: []string{carol},
		Hashes: []string{strings.Repeat("e", 64)}})
	if err != nil {
		t.Fatal(err)
	}
	for _, v := range []removals.Version{version(bob, "lamp", 1, 100), version(mallory, "lamp", 1, 100),
		version(bob, "chair", 2, 100), version(bob, "chair", 3, 1<<40), version(carol, "desk", 4, 100)} {
		if !removal.Removes(v) || !memory.Removes(v) {
			t.Errorf("%+v isn't removed now and when it comes later", v)
		}
	}
	for _, v := range []removals.Version{version(bob, "lamp", 2, 100), version(mallory, "chair", 5, 100)} {
		if removal.Removes(v) || memory.Removes(v) {
			t.Errorf("%+v is removed, want it kept", v)
		}
	}

	refused, err := memory.Evict(contract.Eviction{IDs: []string{id(6)}, Keys: []string{"carol"}})
	if err == nil || refused.Removes(version(bob, "lamp", 6, 100)) || memory.Removes(version(bob, "lamp", 6, 100)) {
		t.Errorf("an eviction Validate refuses gives %v, and is kept; want its refusal, and nothing kept", err)
	}
}

// TestTheMemoryForgetsTheOldestDeletionPastItsLimit: past its limit, the memory forgets the oldest deletion first,
// each event or address a request named counted as one; it never forgets an eviction, however many deletions come
// after it.
func TestTheMemoryForgetsTheOldestDeletionPastItsLimit(t *testing.T) {
	memory := newMemory(t, 2)
	if _, err := memory.Evict(contract.Eviction{IDs: []string{id(9)}}); err != nil {
		t.Fatal(err)
	}
	for _, request := range []nostr.Event{
		deletion(bob, 200, []string{"e", id(1)}),
		deletion(bob, 200, []string{"e", id(2)}, []string{"a", address(listing, bob, "chair")}),
	} {
		if _, err := memory.Delete(request); err != nil {
			t.Fatal(err)
		}
	}
	if memory.Removes(version(bob, "lamp", 1, 100)) {
		t.Error("the oldest deletion is kept past the limit")
	}
	if !memory.Removes(version(bob, "lamp", 2, 100)) || !memory.Removes(version(bob, "chair", 3, 100)) {
		t.Error("the newest deletions are forgotten")
	}
	if !memory.Removes(version(bob, "lamp", 9, 100)) {
		t.Error("an eviction is forgotten")
	}
}

// TestTheMemoryRefusesWhatIsntADeletionOrALimit: Delete refuses an event of another kind, and New a limit below zero.
func TestTheMemoryRefusesWhatIsntADeletionOrALimit(t *testing.T) {
	memory := newMemory(t, 0)
	if _, err := memory.Delete(nostr.Event{ID: id(1), PubKey: bob, Kind: listing}); !errors.Is(err,
		removals.ErrNotDeletion) {
		t.Errorf("a listing given as a deletion gives %v, want ErrNotDeletion", err)
	}
	if _, err := removals.New(removals.Options{Limit: -1}); !errors.Is(err, removals.ErrOptions) {
		t.Errorf("a limit below zero gives %v, want ErrOptions", err)
	}
}

// TestVersionOfAnEvent: an event's version is its address, for an addressable or a replaceable one, its author, its
// ID and its created_at.
func TestVersionOfAnEvent(t *testing.T) {
	event := nostr.Event{ID: id(1), PubKey: bob, CreatedAt: 100, Kind: listing, Tags: [][]string{{"d", "lamp"}}}
	if got := removals.VersionOf(event); got != version(bob, "lamp", 1, 100) {
		t.Errorf("the version of %+v is %+v", event, got)
	}
	note := nostr.Event{ID: id(2), PubKey: bob, CreatedAt: 100, Kind: 1}
	if got, want := removals.VersionOf(note), (removals.Version{Author: bob, ID: id(2), CreatedAt: 100}); got != want {
		t.Errorf("the version of a note is %+v, want %+v, with no address", got, want)
	}
}
