package facts_test

import (
	"bytes"
	"errors"
	"fmt"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/facts"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// spaced is in with its JSON spaced as a client may send it: bytes no encoder of the relay's would write again, which
// only a store that keeps the exact bytes gives back.
func spaced(in policy.Input) policy.Input {
	in.Raw = bytes.ReplaceAll(in.Raw, []byte(`":`), []byte(`": `))
	return in
}

// checkGivenBack fails the test unless got is in, held at its Now with reasons, byte for byte.
func checkGivenBack(t *testing.T, got facts.HeldEvent, in policy.Input, reasons []nostr.Reason) {
	t.Helper()
	if !bytes.Equal(got.Raw, in.Raw) {
		t.Errorf("bytes out %s, want the bytes in %s", got.Raw, in.Raw)
	}
	if !slices.Equal(got.Reasons, reasons) {
		t.Errorf("reasons out %v, want %v", got.Reasons, reasons)
	}
	if !got.At.Equal(in.Now) {
		t.Errorf("held at %v, want %v", got.At, in.Now)
	}
}

func TestAnApprovedEventComesOutAsItWentIn(t *testing.T) {
	clock := testkit.NewManualClock(noon)
	o := options(t.TempDir(), clock)
	store := open(t, o)
	bike := spaced(bob.Input(listing("bike", 1), start.Add(time.Minute)))
	store.Hold(bike, heldReasons)

	approved, err := store.Approve(bike.Event.ID)
	if err != nil {
		t.Fatalf("Approve: %v", err)
	}
	checkGivenBack(t, approved, bike, heldReasons)
	approved.Raw[0] = 'X'
	if _, held := store.Held(bike.Event.ID); held {
		t.Error("an approved event is still held")
	}
	if !store.Approved(bike.Event.ID) {
		t.Error("an approved event isn't approved")
	}
	again, err := store.Approve(bike.Event.ID)
	if err != nil {
		t.Fatalf("Approve again: %v", err)
	}
	checkGivenBack(t, again, bike, heldReasons)

	if err := store.Close(); err != nil {
		t.Fatalf("Close: %v", err)
	}
	store = open(t, o)
	if !store.Approved(bike.Event.ID) {
		t.Error("after a restart, the approval is gone")
	}
	afterRestart, err := store.Approve(bike.Event.ID)
	if err != nil {
		t.Fatalf("Approve after a restart: %v", err)
	}
	checkGivenBack(t, afterRestart, bike, heldReasons)

	// The import brings the event back, and the chain accepts it: the approval did its work.
	store.Accept(bob.Input(listing("bike", 1), noon))
	if store.Approved(bike.Event.ID) {
		t.Error("an approved event the chain accepted is approved still")
	}
	if _, err := store.Approve(bike.Event.ID); !errors.Is(err, facts.ErrNotHeld) {
		t.Errorf("Approve of an accepted event: %v, want ErrNotHeld", err)
	}
	if err := store.Close(); err != nil {
		t.Fatalf("Close: %v", err)
	}
	if open(t, o).Approved(bike.Event.ID) {
		t.Error("after a restart, an accepted approval is back")
	}
}

func TestARejectedEventComesOutAsItWentIn(t *testing.T) {
	clock := testkit.NewManualClock(noon)
	o := options(t.TempDir(), clock)
	store := open(t, o)
	reasons := []nostr.Reason{policy.HoldFor("price").Reason}
	held := spaced(carol.Input(desk, start.Add(2*time.Minute)))
	store.Hold(held, reasons)
	bike := bob.Input(listing("bike", 1), start.Add(time.Minute))
	store.Hold(bike, heldReasons)
	if _, err := store.Approve(bike.Event.ID); err != nil {
		t.Fatalf("Approve: %v", err)
	}

	rejected, err := store.Reject(held.Event.ID)
	if err != nil {
		t.Fatalf("Reject: %v", err)
	}
	checkGivenBack(t, rejected, held, reasons)
	// A moderator may refuse an event they approved, before the import brings it back.
	changedMind, err := store.Reject(bike.Event.ID)
	if err != nil {
		t.Fatalf("Reject of an approved event: %v", err)
	}
	checkGivenBack(t, changedMind, bike, heldReasons)
	if err := store.Close(); err != nil {
		t.Fatalf("Close: %v", err)
	}
	store = open(t, o)
	for _, id := range []string{held.Event.ID, bike.Event.ID} {
		if _, held := store.Held(id); held {
			t.Errorf("a rejected event is held after a restart")
		}
		if store.Approved(id) {
			t.Errorf("a rejected event is approved after a restart")
		}
		if _, err := store.Reject(id); !errors.Is(err, facts.ErrNotHeld) {
			t.Errorf("Reject again: %v, want ErrNotHeld", err)
		}
		if _, err := store.Approve(id); !errors.Is(err, facts.ErrNotHeld) {
			t.Errorf("Approve of a rejected event: %v, want ErrNotHeld", err)
		}
	}
	if _, err := store.Approve(idOf(alice, note(0))); !errors.Is(err, facts.ErrNotHeld) {
		t.Errorf("Approve of an event never held: %v, want ErrNotHeld", err)
	}
}

func TestADecisionTheDiskRefusedChangesNothing(t *testing.T) {
	clock := testkit.NewManualClock(noon)
	o := options(t.TempDir(), clock)
	disk := &failingFiles{Files: journal.SystemFiles()}
	o.Files = disk
	store := open(t, o)
	bike := bob.Input(listing("bike", 1), start.Add(time.Minute))
	store.Hold(bike, heldReasons)
	disk.failing = true
	if _, err := store.Approve(bike.Event.ID); !errors.Is(err, errDiskFull) {
		t.Errorf("Approve on a full disk: %v, want its error", err)
	}
	if _, err := store.Reject(bike.Event.ID); !errors.Is(err, errDiskFull) {
		t.Errorf("Reject on a full disk: %v, want its error", err)
	}
	if reason, held := store.Held(bike.Event.ID); !held || reason != heldReasons[0] {
		t.Errorf("after decisions the disk refused, held with %v (%v), want held as before", reason, held)
	}
	if store.Approved(bike.Event.ID) {
		t.Error("an approval the disk refused is approved")
	}
	disk.failing = false
	if _, err := store.Approve(bike.Event.ID); err != nil {
		t.Errorf("Approve once the disk takes writes: %v", err)
	}
}

// bikeAt is bob's bike listing as he made it minutes after start, saying text: one version of its address.
func bikeAt(minutes int, text string) policy.Input {
	event := listing("bike", minutes)
	event.Content = text
	return bob.Input(event, start.Add(time.Duration(minutes)*time.Minute))
}

func TestANewerVersionOfAHeldAddressReplacesTheOlder(t *testing.T) {
	clock := testkit.NewManualClock(noon)
	o := options(t.TempDir(), clock)
	store := open(t, o)
	fake := &policytest.Facts{Now: clock.Now}
	first, second, older := bikeAt(1, "first"), bikeAt(5, "second"), bikeAt(3, "older")
	// Two versions made in one second: NIP-01 keeps the one with the lower ID.
	tie := bikeAt(5, "the same second")
	lower, higher := second, tie
	if tie.Event.ID < second.Event.ID {
		lower, higher = tie, second
	}
	helmet := bob.Input(listing("helmet", 2), start.Add(2*time.Minute))
	alicesBike := alice.Input(listing("bike", 1), start.Add(time.Minute))
	versions := []struct {
		name string
		in   policy.Input
		want bool
	}{
		{"the first version, which a newer one replaced", first, false},
		{"the newest version, of the two in its second the one with the lower ID", lower, true},
		{"the version of the same second with the higher ID", higher, false},
		{"a version older than the one held, held after it", older, false},
		{"another address of the same key's", helmet, true},
		{"another key's address with the same d", alicesBike, true},
	}
	for _, w := range []policy.FactsWriter{store, fake} {
		for _, in := range []policy.Input{first, helmet, alicesBike, second, older, tie} {
			w.Hold(in, heldReasons)
		}
	}
	held := func(f policy.Facts) []bool {
		var got []bool
		for _, version := range versions {
			_, isHeld := f.Held(version.in.Event.ID)
			got = append(got, isHeld)
		}
		return got
	}
	for index, isHeld := range held(store) {
		if version := versions[index]; isHeld != version.want {
			t.Errorf("%s: held %v, want %v", version.name, isHeld, version.want)
		}
	}
	if got, want := held(fake), held(store); !slices.Equal(got, want) {
		t.Errorf("the contract's fake holds %v, the store %v", got, want)
	}
	if err := store.Close(); err != nil {
		t.Fatalf("Close: %v", err)
	}
	store = open(t, o)
	if got, want := held(store), held(fake); !slices.Equal(got, want) {
		t.Errorf("after a restart the store holds %v, want %v", got, want)
	}

	// A moderator approves the version held: the store records it, and the fake is told so (Held.Approved).
	if _, err := store.Approve(lower.Event.ID); err != nil {
		t.Fatalf("Approve: %v", err)
	}
	marked := fake.Holds[lower.Event.ID]
	marked.Approved = true
	fake.Holds[lower.Event.ID] = marked
	// An approved version waits for its import: it keeps out an older version, and a newer one is held beside it, not
	// in its place.
	olderThanApproved, newest := bikeAt(4, "older than the approved one"), bikeAt(9, "newest")
	for _, w := range []policy.FactsWriter{store, fake} {
		w.Hold(olderThanApproved, heldReasons)
		w.Hold(newest, heldReasons)
	}
	beside := func(f policy.Facts, isApproved bool) string {
		_, older := f.Held(olderThanApproved.Event.ID)
		_, newer := f.Held(newest.Event.ID)
		_, approved := f.Held(lower.Event.ID)
		return fmt.Sprintf("the older held %v, the newest held %v, the approved one held %v and approved %v", older,
			newer, approved, isApproved)
	}
	want := "the older held false, the newest held true, the approved one held false and approved true"
	if got := beside(store, store.Approved(lower.Event.ID)); got != want {
		t.Errorf("the store answers %s, want %s", got, want)
	}
	if got := beside(fake, fake.Holds[lower.Event.ID].Approved); got != want {
		t.Errorf("the contract's fake answers %s, want %s", got, want)
	}
}

func TestAVersionOlderThanAnApprovedOneIsntHeld(t *testing.T) {
	clock := testkit.NewManualClock(noon)
	o := options(t.TempDir(), clock)
	store := open(t, o)
	approved := bikeAt(5, "approved")
	store.Hold(approved, heldReasons)
	if _, err := store.Approve(approved.Event.ID); err != nil {
		t.Fatalf("Approve: %v", err)
	}
	// The relay will serve the approved version once it's imported, so it would never serve an older one.
	store.Hold(bikeAt(3, "older"), heldReasons)
	if _, isHeld := store.Held(bikeAt(3, "older").Event.ID); isHeld {
		t.Error("a version older than an approved one is held")
	}
	if err := store.Close(); err != nil {
		t.Fatalf("Close: %v", err)
	}
	store = open(t, o)
	store.Hold(bikeAt(4, "older still after a restart"), heldReasons)
	if _, isHeld := store.Held(bikeAt(4, "older still after a restart").Event.ID); isHeld {
		t.Error("after a restart, a version older than an approved one is held")
	}
	if !store.Approved(approved.Event.ID) {
		t.Error("after a restart, the approved version isn't approved")
	}
}

func TestAnAcceptedVersionEndsTheHoldOfAnOlderOne(t *testing.T) {
	clock := testkit.NewManualClock(noon)
	o := options(t.TempDir(), clock)
	store := open(t, o)
	fake := &policytest.Facts{Now: clock.Now}
	pending, accepted := bikeAt(5, "awaiting a decision"), bikeAt(7, "accepted")
	helmet := bob.Input(listing("helmet", 2), start.Add(2*time.Minute))
	lamp := bob.Input(listing("lamp", 2), start.Add(2*time.Minute)) // which a moderator approves
	heldNow := func(f policy.Facts, approved func(id string) bool) string {
		_, bike := f.Held(pending.Event.ID)
		_, other := f.Held(helmet.Event.ID)
		return fmt.Sprintf("the bike held %v, the helmet held %v, the lamp approved %v", bike, other,
			approved(lamp.Event.ID))
	}
	approvedByTheFake := func(id string) bool { return fake.Holds[id].Approved }
	tests := []struct {
		name   string
		accept policy.Input
		want   string
	}{
		{"an older version accepted", bikeAt(1, "older"),
			"the bike held true, the helmet held true, the lamp approved true"},
		// The relay serves the newer version, so it would never serve the one awaiting a decision.
		{"a newer version accepted", accepted, "the bike held false, the helmet held true, the lamp approved true"},
		// An approved version waits for its import, whichever version the chain accepts meanwhile.
		{"a newer version of an approved one accepted", bob.Input(listing("lamp", 9), start.Add(9*time.Minute)),
			"the bike held false, the helmet held true, the lamp approved true"},
		// The import brings the approved version back, and the chain accepts it: the approval did its work.
		{"the approved version accepted", lamp, "the bike held false, the helmet held true, the lamp approved false"},
	}
	for _, w := range []policy.FactsWriter{store, fake} {
		w.Hold(pending, heldReasons)
		w.Hold(helmet, heldReasons)
		w.Hold(lamp, heldReasons)
	}
	if _, err := store.Approve(lamp.Event.ID); err != nil {
		t.Fatalf("Approve: %v", err)
	}
	marked := fake.Holds[lamp.Event.ID]
	marked.Approved = true
	fake.Holds[lamp.Event.ID] = marked
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			for _, w := range []policy.FactsWriter{store, fake} {
				w.Accept(test.accept)
			}
			if got := heldNow(store, store.Approved); got != test.want {
				t.Errorf("the store answers %s, want %s", got, test.want)
			}
			if got := heldNow(fake, approvedByTheFake); got != test.want {
				t.Errorf("the contract's fake answers %s, want %s", got, test.want)
			}
		})
	}
	if _, err := store.Approve(pending.Event.ID); !errors.Is(err, facts.ErrNotHeld) {
		t.Errorf("Approve of a version older than an accepted one: %v, want ErrNotHeld", err)
	}
	if err := store.Close(); err != nil {
		t.Fatalf("Close: %v", err)
	}
	again := open(t, o)
	if got, want := heldNow(again, again.Approved),
		"the bike held false, the helmet held true, the lamp approved false"; got != want {
		t.Errorf("after a restart the store answers %s, want %s", got, want)
	}
}

func TestTheStoreKnowsTheAddressesItHoldsAVersionOf(t *testing.T) {
	clock := testkit.NewManualClock(noon)
	o := options(t.TempDir(), clock)
	store := open(t, o)
	fake := &policytest.Facts{Now: clock.Now}
	bike, helmet := bikeAt(1, "awaiting a decision"), bob.Input(listing("helmet", 2), start.Add(2*time.Minute))
	lamp := expiring(bob, "lamp", 3, noon.Add(time.Hour))
	for _, w := range []policy.FactsWriter{store, fake} {
		for _, in := range []policy.Input{bike, helmet, lamp, bob.Input(note(4), start)} { // a note has no address
			w.Hold(in, heldReasons)
		}
	}
	heldAt := func(f policy.Facts) string {
		var got []string
		for _, d := range []string{"bike", "helmet", "lamp", "desk"} {
			got = append(got, fmt.Sprintf("%s %v", d, f.HeldAt(addressOf(bob, d))))
		}
		return fmt.Sprint(got)
	}
	steps := []struct {
		name string
		do   func()
		want string
	}{
		{"held for review", func() {}, "[bike true helmet true lamp true desk false]"},
		// An approved version awaits its import: the relay holds it still.
		{"the bike approved", func() {
			if _, err := store.Approve(bike.Event.ID); err != nil {
				t.Fatalf("Approve: %v", err)
			}
			marked := fake.Holds[bike.Event.ID]
			marked.Approved = true
			fake.Holds[bike.Event.ID] = marked
		}, "[bike true helmet true lamp true desk false]"},
		{"the store opened again", func() {
			if err := store.Close(); err != nil {
				t.Fatalf("Close: %v", err)
			}
			store = open(t, o)
		}, "[bike true helmet true lamp true desk false]"},
		{"the helmet rejected", func() {
			if _, err := store.Reject(helmet.Event.ID); err != nil {
				t.Fatalf("Reject: %v", err)
			}
			delete(fake.Holds, helmet.Event.ID)
		}, "[bike true helmet false lamp true desk false]"},
		{"the lamp lapsed at its expiry", func() { clock.Advance(time.Hour) },
			"[bike true helmet false lamp false desk false]"},
		// The import brings the approved version back, and the chain accepts it: the relay serves it.
		{"the bike accepted", func() {
			for _, w := range []policy.FactsWriter{store, fake} {
				w.Accept(bike)
			}
		}, "[bike false helmet false lamp false desk false]"},
	}
	for _, step := range steps {
		step.do()
		if got := heldAt(store); got != step.want {
			t.Errorf("%s: the store holds a version at %s, want %s", step.name, got, step.want)
		}
		if got := heldAt(fake); got != step.want {
			t.Errorf("%s: the contract's fake holds a version at %s, want %s", step.name, got, step.want)
		}
	}
}
