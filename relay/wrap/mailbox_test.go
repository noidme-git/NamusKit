package wrap_test

import (
	"encoding/json"
	"io"
	"reflect"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/seal/sealtest"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/wrap"
)

// testNow is when the tests wrap: 24 December 2026, 10:33:20 UTC.
var testNow = time.Unix(1766572400, 0)

// fixedNow is the tests' clock, which always shows testNow.
func fixedNow() time.Time {
	return testNow
}

// twoDays is NIP-59's suggested spread for a seal's and a wrap's dates, in seconds.
const twoDays = 2 * 24 * 60 * 60

// newMailbox is the mailbox of the key seed works out (sealtest), with the default options, its randomness from a
// reader that gives the same bytes on every run.
func newMailbox(seed string, random io.Reader) *wrap.Mailbox {
	return wrap.NewMailbox(sealtest.NewHolder(seed), random, fixedNow, wrap.Options{})
}

// message is a private message (NIP-17's kind 14) to the key to, as its sender writes it before wrapping it: no
// author, ID or signature yet.
func message(to, text string) nostr.Event {
	return nostr.Event{CreatedAt: testNow.Unix(), Kind: 14, Tags: [][]string{{"p", to}}, Content: text}
}

// sent is message as the rumor its sender, the key from, wrapped: its author from, its ID its own, unsigned.
func sent(from, to, text string) nostr.Event {
	rumor := message(to, text)
	rumor.PubKey = from
	rumor.ID = rumor.ComputeID()
	return rumor
}

func TestWrapRoundTripsWithFixedRandomness(t *testing.T) {
	ctx := t.Context()
	alice, bob := sealtest.NewHolder("alice").PublicKey(), sealtest.NewHolder("bob").PublicKey()
	wrapOnce := func() nostr.Event {
		wrapped, err := newMailbox("alice", testkit.Random("round trip")).Wrap(ctx, message(bob, "Hello, Bob"), bob)
		if err != nil {
			t.Fatal(err)
		}
		return wrapped
	}
	wrapped := wrapOnce()
	if again := wrapOnce(); !reflect.DeepEqual(again, wrapped) {
		t.Error("the same randomness and the same time made another wrap")
	}

	raw, err := json.Marshal(wrapped)
	if err != nil {
		t.Fatal(err)
	}
	if parsed, err := nostr.ParseEvent(raw); err != nil || parsed.Verify() != nil {
		t.Fatalf("the wrap isn't an event a relay keeps: %v", err)
	}
	if wrapped.Kind != 1059 || !slices.EqualFunc(wrapped.Tags, [][]string{{"p", bob}}, slices.Equal) {
		t.Errorf("wrap: kind %d, tags %v; want 1059 and bob's p alone", wrapped.Kind, wrapped.Tags)
	}
	if wrapped.PubKey == alice || wrapped.PubKey == bob {
		t.Error("the wrap is signed by the sender's or the recipient's key, not a key of its own")
	}

	opened, err := newMailbox("bob", testkit.Random("opening")).Unwrap(ctx, wrapped)
	if err != nil {
		t.Fatal(err)
	}
	if want := sent(alice, bob, "Hello, Bob"); !reflect.DeepEqual(opened.Rumor, want) {
		t.Errorf("rumor:\n got %#v\nwant %#v", opened.Rumor, want)
	}
	if seal := opened.Seal; seal.Kind != 13 || seal.PubKey != alice || len(seal.Tags) != 0 || seal.Verify() != nil {
		t.Errorf("seal: kind %d from %s, tags %v, verify %v; want 13 from alice, no tags, verified", seal.Kind,
			seal.PubKey, seal.Tags, seal.Verify())
	}
}

func TestWrapDatesTheSealAndTheWrapWithinTheSpread(t *testing.T) {
	ctx := t.Context()
	bob := sealtest.NewHolder("bob").PublicKey()
	tests := []struct {
		name   string
		spread time.Duration
		window int64
	}{
		{"by default, two days", 0, twoDays},
		{"a relay's own window", 15 * time.Minute, 15 * 60},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			alice := wrap.NewMailbox(sealtest.NewHolder("alice"), testkit.Random("dates"), fixedNow,
				wrap.Options{DateSpread: test.spread})
			bobs := newMailbox("bob", testkit.Random("opening"))
			now := testNow.Unix()
			var earlyHalf, apart bool
			for range 32 {
				wrapped, err := alice.Wrap(ctx, message(bob, "When?"), bob)
				if err != nil {
					t.Fatal(err)
				}
				opened, err := bobs.Unwrap(ctx, wrapped)
				if err != nil {
					t.Fatal(err)
				}
				for _, date := range []int64{wrapped.CreatedAt, opened.Seal.CreatedAt} {
					if date > now || date < now-test.window {
						t.Fatalf("dated %d, outside %d to %d", date, now-test.window, now)
					}
					earlyHalf = earlyHalf || date < now-test.window/2
				}
				apart = apart || wrapped.CreatedAt != opened.Seal.CreatedAt
				if opened.Rumor.CreatedAt != now {
					t.Errorf("the rumor is dated %d; want its own date, %d", opened.Rumor.CreatedAt, now)
				}
			}
			if !earlyHalf || !apart {
				t.Errorf("over 32 wraps, a date in the window's earlier half: %v; a seal and its wrap dated apart: %v",
					earlyHalf, apart)
			}
		})
	}
}
