package policytest_test

import (
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
)

func TestFactsKeepAnApprovalUntilTheEventIsAccepted(t *testing.T) {
	alice := policytest.NewSender("alice")
	held, other := alice.Input(note, now), alice.Input(nostr.Event{CreatedAt: now.Unix(), Kind: 1, Content: "b"}, now)
	f := &policytest.Facts{}
	f.Hold(held, []nostr.Reason{policy.HoldFor("new-key").Reason})
	f.Hold(other, []nostr.Reason{policy.HoldFor("new-key").Reason})
	if f.Approved(held.Event.ID) {
		t.Error("a held event approved before a moderator approved it")
	}

	approved := f.Holds[held.Event.ID]
	approved.Approved = true
	f.Holds[held.Event.ID] = approved
	if _, isHeld := f.Held(held.Event.ID); isHeld || !f.Approved(held.Event.ID) {
		t.Errorf("once approved, held %v and approved %v, want only approved", isHeld, f.Approved(held.Event.ID))
	}

	f.Accept(other)
	if !f.Approved(held.Event.ID) {
		t.Error("accepting another event took the approval")
	}
	f.Accept(held)
	if _, kept := f.Holds[held.Event.ID]; kept || f.Approved(held.Event.ID) {
		t.Errorf("once accepted, kept %v and approved %v, want neither", kept, f.Approved(held.Event.ID))
	}
	if _, isHeld := f.Held(other.Event.ID); !isHeld {
		t.Error("the other event, never approved, no longer held")
	}
}
