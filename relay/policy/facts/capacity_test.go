package facts_test

import (
	"slices"
	"strconv"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/facts"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// madeUpKeys are count senders, each with a key of its own, as a writer makes keys up: "key 0", "key 1" and on.
func madeUpKeys(count int) []policytest.Sender {
	senders := make([]policytest.Sender, count)
	for index := range senders {
		senders[index] = policytest.NewSender("key " + strconv.Itoa(index))
	}
	return senders
}

// acceptNote has store accept a note by sender, made and taken minutes after start.
func acceptNote(store *facts.Store, sender policytest.Sender, minutes int) {
	store.Accept(sender.Input(note(minutes), start.Add(time.Duration(minutes)*time.Minute)))
}

// checkForgotten fails the test unless store has forgotten the senders forgotten names, by their index in senders,
// and keeps every other one as first seen; when says when it asks.
func checkForgotten(t *testing.T, when string, store *facts.Store, senders []policytest.Sender, forgotten ...int) {
	t.Helper()
	for index, sender := range senders {
		_, seen := store.FirstSeen(sender.Signer.PublicKey())
		if want := !slices.Contains(forgotten, index); seen != want {
			t.Errorf("%s: key %d seen: %v, want %v", when, index, seen, want)
		}
	}
}

// TestAStorePastItsBoundForgetsTheKeysItFirstSawLongestAgo: a store that keeps more than MaxFacts facts doesn't
// refuse what adds more: it forgets the keys it first saw longest ago, until it keeps seven eighths of MaxFacts, so
// it forgets once for each eighth of MaxFacts it takes in. A key it forgot looks new, as a key it never saw does, and
// its next event is its first again.
func TestAStorePastItsBoundForgetsTheKeysItFirstSawLongestAgo(t *testing.T) {
	clock := testkit.NewManualClock(start)
	o := options(t.TempDir(), clock)
	o.MaxFacts = 16
	store := open(t, o)
	senders := madeUpKeys(19)
	for index := range 16 {
		acceptNote(store, senders[index], index)
	}
	checkForgotten(t, "at the bound", store, senders[:16])
	acceptNote(store, senders[16], 16)
	checkForgotten(t, "a key past the bound", store, senders[:17], 0, 1, 2)
	acceptNote(store, senders[17], 17)
	acceptNote(store, senders[18], 18)
	checkForgotten(t, "back at the bound", store, senders, 0, 1, 2)

	store.Accept(senders[0].Input(note(60), start.Add(time.Hour)))
	checkForgotten(t, "the first key again, past the bound", store, senders, 1, 2, 3, 4, 5)
	if at, _ := store.FirstSeen(senders[0].Signer.PublicKey()); !at.Equal(start.Add(time.Hour)) {
		t.Errorf("the first key, once forgotten, is first seen at %v, want its next event's time, %v", at,
			start.Add(time.Hour))
	}
}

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
