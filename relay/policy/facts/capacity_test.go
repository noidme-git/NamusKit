package facts_test

import (
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// TestTheStoreIsFullAtItsBounds: a store is full for any event once it keeps MaxFacts facts, as a snapshot counts
// them, and for an event it would hold once it keeps MaxHeldBytes bytes of held events; a store opened again counts
// what it replays; and a held event a moderator refuses, or one that lapses, makes room again.
func TestTheStoreIsFullAtItsBounds(t *testing.T) {
	clock := testkit.NewManualClock(start)
	dir := t.TempDir()
	bike := expiring(bob, "bike", 1, start.Add(time.Hour))
	o := options(dir, clock)
	o.MaxFacts, o.MaxHeldBytes = 4, len(bike.Raw)
	store := open(t, o)
	checkFull := func(when string, store interface{ Full(hold bool) bool }, wantAny, wantHeld bool) {
		t.Helper()
		if got := store.Full(false); got != wantAny {
			t.Errorf("%s: full for an event it would accept: %v, want %v", when, got, wantAny)
		}
		if got := store.Full(true); got != wantHeld {
			t.Errorf("%s: full for an event it would hold: %v, want %v", when, got, wantHeld)
		}
	}
	checkFull("empty", store, false, false)
	store.Accept(alice.Input(note(0), start))
	store.Hold(bike, heldReasons)
	checkFull("with three facts, and an event's bytes held", store, false, true)
	store.SetTally("quota:new:"+alice.Signer.PublicKey(), policy.Tally{N: 1})
	checkFull("with four facts", store, true, true)

	store.Close()
	again := open(t, o)
	checkFull("opened again", again, true, true)
	if _, err := again.Reject(bike.Event.ID); err != nil {
		t.Fatalf("Reject: %v", err)
	}
	checkFull("once the held event is refused", again, false, false)

	again.Hold(bike, heldReasons)
	checkFull("holding it again", again, true, true)
	clock.Advance(time.Hour)
	checkFull("once it lapses", again, false, false)
}

// TestTheStoreTakesDefaultBounds: options that give no bounds take the defaults, which hold far more than a test's
// facts.
func TestTheStoreTakesDefaultBounds(t *testing.T) {
	store := open(t, options(t.TempDir(), testkit.NewManualClock(start)))
	store.Accept(alice.Input(note(0), start))
	store.Hold(bob.Input(listing("bike", 1), start), heldReasons)
	if store.Full(false) || store.Full(true) {
		t.Error("a store with the default bounds is full with three facts")
	}
}
