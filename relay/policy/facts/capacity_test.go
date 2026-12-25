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

// TestTheOrderAStoreForgetsInOutlastsARestart: a store opened again forgets the keys in the order it first saw them,
// though a compaction put a snapshot of its facts in its journal's place.
func TestTheOrderAStoreForgetsInOutlastsARestart(t *testing.T) {
	clock := testkit.NewManualClock(start)
	o := options(t.TempDir(), clock)
	o.MaxFacts, o.Bound = 16, 4
	store := open(t, o)
	senders := madeUpKeys(16)
	for index := range 15 {
		acceptNote(store, senders[index], index)
	}
	// One address written again and again: the journal grows to twice its facts, and is compacted to a snapshot.
	for hour := range 22 {
		store.SetAddress(addressOf(alice, "phone"), policy.AddressFacts{Category: "phones",
			Expires: start.Add(time.Duration(hour+48) * time.Hour)})
	}
	if held := journalLines(t, o.Dir); held >= 32 {
		t.Fatalf("the journal holds %d lines: it was never compacted", held)
	}
	if err := store.Close(); err != nil {
		t.Fatalf("Close: %v", err)
	}
	again := open(t, o)
	checkForgotten(t, "opened again, at the bound", again, senders[:15])
	acceptNote(again, senders[15], 15)
	checkForgotten(t, "a key past the bound", again, senders, 0, 1, 2)
}

// TestAStoreOpenedPastItsBoundMakesRoomAsItReplays: a store opened on a journal of more facts than its bound, as once
// an operator lowers it, makes room as it replays the journal, so it keeps to its bound from the start.
func TestAStoreOpenedPastItsBoundMakesRoomAsItReplays(t *testing.T) {
	clock := testkit.NewManualClock(start)
	o := options(t.TempDir(), clock)
	store := open(t, o)
	senders := madeUpKeys(20)
	for index, sender := range senders {
		acceptNote(store, sender, index)
	}
	if err := store.Close(); err != nil {
		t.Fatalf("Close: %v", err)
	}
	o.MaxFacts = 16
	// Past the bound at the seventeenth key it replays, it forgets the first three, keeping fourteen; past it again at
	// the twentieth, the next three.
	checkForgotten(t, "opened with a bound of sixteen", open(t, o), senders, 0, 1, 2, 3, 4, 5)
}

// TestMakingRoomForgetsEveryAddressThatHoldsNoSlotFirst: making room, a store forgets every address that holds no slot
// before it forgets a key: one a deletion or a takedown freed, one that has lapsed, and one in no category, as a sold
// item's is. A version at an address it forgot starts a new item, as one at a new address does, so no cap loosens. It
// keeps every address that holds a slot.
func TestMakingRoomForgetsEveryAddressThatHoldsNoSlotFirst(t *testing.T) {
	clock := testkit.NewManualClock(start)
	o := options(t.TempDir(), clock)
	o.MaxFacts = 8
	store := open(t, o)
	addresses := []struct {
		d     string
		facts policy.AddressFacts
		kept  bool // whether the store keeps it as it makes room, an hour on
	}{
		{"phone", policy.AddressFacts{Category: "phones", Published: start}, true},
		{"case", policy.AddressFacts{Category: "phones", Published: start, Expires: start.Add(2 * time.Hour)}, true},
		{"car", policy.AddressFacts{Category: "cars", Published: start, Expires: start.Add(time.Hour)}, false},
		{"bike", policy.AddressFacts{Category: "bikes", Published: start, Freed: true}, false},
		{"lamp", policy.AddressFacts{Published: start}, false},
	}
	for _, each := range addresses {
		store.SetAddress(addressOf(alice, each.d), each.facts)
	}
	senders := madeUpKeys(4)
	for index := range 3 {
		acceptNote(store, senders[index], index)
	}
	clock.Advance(time.Hour) // the car lapses
	acceptNote(store, senders[3], 60)
	for _, each := range addresses {
		if _, found := store.Address(addressOf(alice, each.d)); found != each.kept {
			t.Errorf("alice's %s kept: %v, want %v", each.d, found, each.kept)
		}
	}
	checkForgotten(t, "once it made room", store, senders)
	if live := store.Live(alice.Signer.PublicKey(), "phones"); live != 2 {
		t.Errorf("alice has %d live in phones, want 2", live)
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
