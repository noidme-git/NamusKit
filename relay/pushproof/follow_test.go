package pushproof_test

import (
	"context"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/follow/followtest"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/pushproof"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// TestMemoryFollowsTheRelaysGiftWraps wires a memory as a push relay's command does: a follower reads the relay's
// gift wraps as they arrive, live only, and hands each on to the memory with the time on the command's clock. The
// relay is a fake, and the clock one the test moves.
func TestMemoryFollowsTheRelaysGiftWraps(t *testing.T) {
	seller, buyer := key(1), key(2)
	clock := testkit.NewManualClock(start())
	source := followtest.NewSource()
	source.Store(wrap(1, seller)) // accepted before the follower started: no proof
	memory := newMemory(t, pushproof.Options{})

	live := make(chan struct{})
	handed := make(chan string, 16)
	follower, err := follow.New(source, nostr.Filter{Kinds: []nostr.Kind{giftWrap}}, follow.Options{
		Mode:  follow.LiveOnly,
		Clock: clock,
		OnState: func(s follow.State) {
			if s == follow.Live {
				close(live)
			}
		},
	})
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan error, 1)
	go func() {
		done <- follower.Run(ctx, func(e nostr.Event) error {
			memory.Remember(e, clock.Now())
			handed <- e.ID
			return nil
		})
	}()
	t.Cleanup(func() {
		cancel()
		<-done
	})
	<-live

	source.Publish(wrap(2, seller), wrap(3, buyer))
	for range 2 {
		<-handed
	}
	clock.Advance(4 * time.Minute)
	source.Publish(wrap(4, seller))
	<-handed

	run(t, memory, []check{
		{proof(1), seller, 4 * time.Minute, pushproof.ErrNotSeen},
		{proof(2), seller, 4 * time.Minute, nil},
		{proof(3), seller, 4 * time.Minute, pushproof.ErrWrongKey},
		{proof(3), buyer, 4 * time.Minute, nil},
		{proof(2), seller, 5 * time.Minute, pushproof.ErrUsed},
		{proof(4), seller, 11 * time.Minute, nil},
	})
	clock.Advance(10 * time.Minute)
	if got := memory.Counts(clock.Now()).Held; got != 1 {
		t.Errorf("holds %d ten minutes on, want only the wrap seen last", got)
	}
}
