package nostrtest_test

import (
	"context"
	"reflect"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
)

var _ nostr.Signer = nostrtest.Signer{}

// The Swift kits' test support pins the public key of the Nostr key it works out from "alice", made there by
// libsecp256k1 (Tests/NamusKitTestingTests/Molecules/TestSeedKeysTests.swift): the same seed is the same person here.
func TestNewSignerWorksKeysOutAsTheKitsDo(t *testing.T) {
	const alice = "89204eba7be17b1415d13b3a7b6718a2b356d0fea7fd139d1acd46e888f69601"
	if got := nostrtest.NewSigner("alice").PublicKey(); got != alice {
		t.Errorf("alice's public key: got %s, want %s", got, alice)
	}
	if nostrtest.NewSigner("bob").PublicKey() == alice {
		t.Error("bob has alice's key")
	}
}

func TestSignedEventsVerify(t *testing.T) {
	signer := nostrtest.NewSigner("alice")
	tests := []struct {
		name  string
		event nostr.Event
	}{
		{"a note with no tags", nostr.Event{CreatedAt: 1700000000, Kind: 1, Content: "hello"}},
		{"tags, and text that needs escapes", nostr.Event{CreatedAt: 1700000000, Kind: 1,
			Tags: [][]string{{"t", "x"}, {"e", "", "a relay"}}, Content: "a \"quote\"\n<and> \u2028 \x00 𝄞"}},
		{"an addressable event", nostr.Event{CreatedAt: 0, Kind: 30402, Tags: [][]string{{"d", "item-1"}}}},
		{"another author's key and an old ID, which signing replaces",
			nostr.Event{PubKey: nostrtest.NewSigner("bob").PublicKey(), ID: "old", Sig: "old", Kind: 1}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			given := test.event
			given.Tags = slices.Clone(test.event.Tags)
			signed, err := signer.Sign(context.Background(), given)
			if err != nil {
				t.Fatalf("Sign: %v", err)
			}
			if err := signed.Verify(); err != nil {
				t.Errorf("Verify: %v", err)
			}
			if signed.PubKey != signer.PublicKey() {
				t.Errorf("PubKey: got %s, want the signer's", signed.PubKey)
			}
			if signed.Tags == nil {
				t.Error("Tags: nil; want an empty list, as ParseEvent reads them")
			}
			if !reflect.DeepEqual(given, test.event) {
				t.Errorf("the event given changed: %+v", given)
			}
			again, _ := signer.Sign(context.Background(), given)
			if !reflect.DeepEqual(again, signed) {
				t.Errorf("signing again gave %s, then %s", signed.Sig, again.Sig)
			}
		})
	}
}

func TestSignStopsWhenTheContextHasEnded(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	if _, err := nostrtest.NewSigner("alice").Sign(ctx, nostr.Event{Kind: 1}); err != context.Canceled {
		t.Errorf("Sign: got %v, want context.Canceled", err)
	}
}

// An event a test made by hand reads back from its JSON as it was, with zeros for the ID and the signature it lacks,
// and one with its own keeps them.
func TestJSONReadsBackAsTheEvent(t *testing.T) {
	signer := nostrtest.NewSigner("alice")
	unsigned := nostr.Event{PubKey: signer.PublicKey(), CreatedAt: 1700000000, Kind: 30402,
		Tags: [][]string{{"d", "item-1"}, {"t"}}, Content: "a \"quote\"\n"}
	signed, err := signer.Sign(t.Context(), unsigned)
	if err != nil {
		t.Fatal(err)
	}
	for _, event := range []nostr.Event{unsigned, signed} {
		want := event
		if event.ID == "" {
			want.ID, want.Sig = strings.Repeat("0", 64), strings.Repeat("0", 128)
		}
		if read, err := nostr.ParseEvent(nostrtest.JSON(event)); err != nil || !reflect.DeepEqual(read, want) {
			t.Errorf("read %+v, %v; want %+v", read, err, want)
		}
	}
}
