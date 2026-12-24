package facts_test

import (
	"bytes"
	"errors"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/facts"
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
