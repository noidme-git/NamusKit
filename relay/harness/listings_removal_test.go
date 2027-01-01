package harness

import (
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
)

// The end of a listing's life, end to end: how each way a listing is removed reaches every part that serves it, and
// that none brings it back. Each flow runs as those of listings_flow_test.go do, on the fake here and on strfry in
// listings_e2e_test.go.

func TestASellersDeletionRemovesEveryVersionOnTheFake(t *testing.T) {
	aSellersDeletionRemovesEveryVersion(t, StartFake)
}

// aSellersDeletionRemovesEveryVersion: a seller deletes a listing they edited, by its address (NIP-09), as the
// public-listings template takes one: the relay serves no version, a search finds none, and neither version comes back
// when it's sent again, while the seller's other listing stays and a stranger's deletion of it is refused.
func aSellersDeletionRemovesEveryVersion(t *testing.T, start relayStarter) {
	const deleted = "deleted: user requested deletion"
	relay := start(t, marketOptions(t, "hold"))
	search := startSearch(t, relay)
	seller, stranger := nostrtest.NewSigner("market-seller"), nostrtest.NewSigner("market-stranger")
	first := signedListing(t, seller, "saw-1", "Hand saw", "A sharp saw.")
	edit := laterVersion(t, seller, first, "A sharp saw, barely used.")
	other := signedListing(t, seller, "saw-2", "Bow saw", "A bow saw.")
	for what, listing := range map[string]nostr.Event{"another listing": other, "a listing": first} {
		if answer := relay.Publish(t, listing); !answer.Accepted {
			t.Fatalf("%s: %+v, want it accepted", what, answer)
		}
	}
	if answer := relay.Publish(t, edit); !answer.Accepted {
		t.Fatalf("the listing's edit: %+v, want it accepted", answer)
	}
	awaitOnly(t, search, edit, other)

	if answer := relay.Publish(t, deletionOf(t, stranger, edit)); answer.Accepted {
		t.Errorf("a stranger's deletion of the listing: %+v, want it refused", answer)
	}
	if answer := relay.Publish(t, deletionOf(t, seller, edit)); !answer.Accepted {
		t.Fatalf("the seller's deletion: %+v, want it accepted", answer)
	}
	awaitOnly(t, search, other)
	servesOnly(t, relay, other)
	for what, version := range map[string]nostr.Event{"the first version": first, "the edit": edit} {
		if answer := relay.Publish(t, version); answer.Accepted || answer.Text != deleted {
			t.Errorf("%s sent again: %+v, want %q", what, answer, deleted)
		}
	}
	servesOnly(t, relay, other)
}

// laterVersion is the listing with another description, dated a second after it, as its seller edits it.
func laterVersion(t *testing.T, seller nostrtest.Signer, listing nostr.Event, description string) nostr.Event {
	t.Helper()
	version, err := seller.Sign(t.Context(), nostr.Event{CreatedAt: listing.CreatedAt + 1, Kind: listing.Kind,
		Tags: listing.Tags, Content: description})
	if err != nil {
		t.Fatal(err)
	}
	return version
}

// deletionOf is author's deletion (NIP-09) of every version of the listing so far, by its address.
func deletionOf(t *testing.T, author nostrtest.Signer, listing nostr.Event) nostr.Event {
	t.Helper()
	request, err := author.Sign(t.Context(), nostr.Event{CreatedAt: listing.CreatedAt + 1, Kind: deletion,
		Tags: [][]string{{"a", addressOf(t, listing)}, {"k", "30402"}}})
	if err != nil {
		t.Fatal(err)
	}
	return request
}

// addressOf is the listing's address, as a tag names it.
func addressOf(t *testing.T, listing nostr.Event) string {
	t.Helper()
	address, isAddressed := listing.Address()
	if !isAddressed {
		t.Fatal("a listing with no address")
	}
	return address.String()
}

// servesOnly fails the test unless the relay serves each of listings, and no other listing.
func servesOnly(t *testing.T, relay *Relay, listings ...nostr.Event) {
	t.Helper()
	served := relay.Read(t, nostr.Filter{Kinds: []nostr.Kind{30402}}).Events
	if !sameEvents(served, listings) {
		t.Errorf("the relay serves %+v, want %+v alone", served, listings)
	}
}

// awaitOnly waits until a search for a saw finds each of listings, and nothing else, as the search relay follows its
// relay, and fails the test when it doesn't within answerWithin.
func awaitOnly(t *testing.T, search searchRelay, listings ...nostr.Event) {
	t.Helper()
	var found []nostr.Event
	for began := time.Now(); time.Since(began) < answerWithin; time.Sleep(2 * retryAfter) {
		if found = finds(t, search, "saw"); sameEvents(found, listings) {
			return
		}
	}
	t.Fatalf("the search finds %+v, want %+v alone", found, listings)
}

// sameEvents reports whether got holds the events of want, each as it was signed, and no other, in any order.
func sameEvents(got, want []nostr.Event) bool {
	ids := func(events []nostr.Event) []string {
		signed := make([]string, 0, len(events))
		for _, event := range events {
			if event.Verify() == nil {
				signed = append(signed, event.ID)
			}
		}
		return slices.Sorted(slices.Values(signed))
	}
	return len(got) == len(want) && slices.Equal(ids(got), ids(want))
}
