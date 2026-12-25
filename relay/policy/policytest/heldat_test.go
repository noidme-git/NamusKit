package policytest_test

import (
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
)

func TestFactsKnowTheAddressesTheyHoldAVersionOf(t *testing.T) {
	alice := policytest.NewSender("alice")
	version := func(d string) policy.Input {
		return alice.Input(nostr.Event{CreatedAt: now.Unix(), Kind: 30402, Tags: [][]string{{"d", d}},
			Content: "an item"}, now)
	}
	at := func(d string) nostr.Address {
		return nostr.Address{Kind: 30402, PubKey: alice.Signer.PublicKey(), Identifier: d}
	}
	one, two := version("one"), version("two")
	f := &policytest.Facts{}
	f.Hold(one, []nostr.Reason{policy.HoldFor("new-key").Reason})
	f.Hold(alice.Input(note, now), []nostr.Reason{policy.HoldFor("new-key").Reason}) // an event with no address
	if !f.HeldAt(at("one")) || f.HeldAt(at("two")) {
		t.Errorf("held at one %v and at two %v, want one alone", f.HeldAt(at("one")), f.HeldAt(at("two")))
	}

	approved := f.Holds[one.Event.ID]
	approved.Approved = true
	f.Holds[one.Event.ID] = approved
	if !f.HeldAt(at("one")) {
		t.Error("an approved version, awaiting its import, isn't held at its address")
	}
	f.Accept(one)
	if f.HeldAt(at("one")) {
		t.Error("the approved version, accepted, is still held at its address")
	}

	f.Hold(two, []nostr.Reason{policy.HoldFor("new-key").Reason})
	delete(f.Holds, two.Event.ID) // a moderator rejected it, and the store forgot it
	if f.HeldAt(at("two")) {
		t.Error("a forgotten version is still held at its address")
	}
}
