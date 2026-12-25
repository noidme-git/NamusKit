package main

import (
	"context"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/follow/followtest"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/relaylink"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// More keys the tests sign with, beside alice and bob.
var (
	carol = nostrtest.NewSigner("carol")
	dave  = nostrtest.NewSigner("dave")
)

// TestKnownAuthors: the keys a namespace's relay knows, by default, are the authors of the events the relay holds, as
// a follower reads them: a key with an event of a kind the profile names is known, for a while after its latest one,
// and a key with none isn't; and beyond its bound, the keys seen least recently are forgotten first.
func TestKnownAuthors(t *testing.T) {
	const (
		note    nostr.Kind = 1
		profile nostr.Kind = 0
	)
	tests := []struct {
		name    string
		known   knownProfile
		stored  []nostr.Event
		advance time.Duration // how far the clock moves once the stored events are read
		want    map[string]bool
	}{
		{"an author is known, and a key with no event isn't", knownProfile{},
			[]nostr.Event{signed(t, alice, note, -time.Hour)}, 0,
			map[string]bool{alice.PublicKey(): true, bob.PublicKey(): false}},
		{"only the kinds the profile names", knownProfile{Kinds: []nostr.Kind{profile}},
			[]nostr.Event{signed(t, alice, profile, -time.Hour), signed(t, bob, note, -time.Hour)}, 0,
			map[string]bool{alice.PublicKey(): true, bob.PublicKey(): false}},
		{"known for a while after the latest event", knownProfile{For: config.Duration(30 * 24 * time.Hour)},
			[]nostr.Event{signed(t, alice, note, -29*24*time.Hour), signed(t, bob, note, -40*24*time.Hour),
				signed(t, carol, note, -27*24*time.Hour)}, 2 * 24 * time.Hour,
			map[string]bool{alice.PublicKey(): false, bob.PublicKey(): false, carol.PublicKey(): true}},
		{"an event dated ahead counts from when it's read", knownProfile{For: config.Duration(time.Hour)},
			[]nostr.Event{signed(t, alice, note, time.Hour)}, 90 * time.Minute,
			map[string]bool{alice.PublicKey(): false}},
		{"the bound keeps the keys seen most recently", knownProfile{MaxKeys: 2},
			[]nostr.Event{signed(t, alice, note, -3*time.Hour), signed(t, bob, note, -2*time.Hour),
				signed(t, carol, note, -time.Hour), signed(t, alice, profile, -10*time.Minute)}, 0,
			map[string]bool{alice.PublicKey(): true, bob.PublicKey(): false, carol.PublicKey(): true,
				dave.PublicKey(): false}},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			source := followtest.NewSource()
			source.Store(tc.stored...)
			clock := testkit.NewManualClock(start)
			states := make(chan follow.State, 16)
			known, err := newKnownAuthors(relaylink.Link{Live: source}, tc.known, follow.Options{Clock: clock,
				OnState: func(s follow.State) { states <- s }})
			if err != nil {
				t.Fatal(err)
			}
			ctx, cancel := context.WithCancel(context.Background())
			stopped := make(chan struct{})
			go func() {
				defer close(stopped)
				_ = known.run(ctx)
			}()
			t.Cleanup(func() {
				cancel()
				<-stopped
			})
			waitForState(t, states, follow.Live)
			clock.Advance(tc.advance)
			for key, want := range tc.want {
				if got := known.IsKnown(key, clock.Now()); got != want {
					t.Errorf("IsKnown(%s) = %t, want %t", key[:8], got, want)
				}
			}
		})
	}
}

// signed is an event of kind by signer, dated by its offset from the fixtures' start.
func signed(t *testing.T, signer nostrtest.Signer, kind nostr.Kind, offset time.Duration) nostr.Event {
	t.Helper()
	event, err := signer.Sign(context.Background(), nostr.Event{CreatedAt: start.Add(offset).Unix(), Kind: kind,
		Content: "a note", Tags: [][]string{}})
	if err != nil {
		t.Fatal(err)
	}
	return event
}

// waitForState waits until a follower tells states it has entered want.
func waitForState(t *testing.T, states <-chan follow.State, want follow.State) {
	t.Helper()
	for {
		select {
		case state := <-states:
			if state == want {
				return
			}
		case <-time.After(10 * time.Second):
			t.Fatalf("the follower never went %v", want)
		}
	}
}
