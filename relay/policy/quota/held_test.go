package quota_test

import (
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
	"github.com/noidme-git/NamusKit/relay/policy/quota"
)

// An event held for review counts toward the quota's daily caps as an accepted one does, so a key, or a network,
// sends no more for review a day than it could have taken live; a held event takes no slot, which only the relay's
// taking it does.

// newKeysHeld is the hold of a new key's events, for a week after the relay first takes one.
var newKeysHeld = quota.HoldConfig{Kinds: counted, When: quota.HoldWhen{NewKey: &quota.NewKeyHold{
	YoungerThan: days(7)}}}

// tightForNew is the new key's cap's refusal, rate-limited for retry.
func tightForNew(retry string) string {
	return "rate-limited: too many new items today for a new key [quota.new-key retry=" + retry + "]"
}

func TestHeldItemsCountTowardTheDailyCaps(t *testing.T) {
	minute := func(n int) time.Time { return noon.Add(time.Duration(n) * time.Minute) }
	q := newQuota(t, quota.QuotaConfig{Kinds: counted, NewKey: &quota.NewKeyQuota{YoungerThan: days(7),
		NewPerDay: atMost(2)}})
	r := newRelay(t, newHold(t, newKeysHeld), q) // a refusal beats a hold, whichever comes first
	r.play(t, []step{
		{"a new key's first item, held", alice.Input(item("one", "bikes", minute(0)), minute(0)), heldNew},
		{"its second", alice.Input(item("two", "bikes", minute(1)), minute(1)), heldNew},
		{"its third today is over its cap: refused, not held", alice.Input(item("three", "bikes", minute(2)),
			minute(2)), tightForNew("43080")},
		{"the next day it may start more", alice.Input(item("three", "bikes", day(1)), day(1)), heldNew},
	})
	if len(r.facts.Holds) != 3 {
		t.Errorf("holding %d events, want the three the cap let through", len(r.facts.Holds))
	}
	for _, d := range []string{"one", "two", "three"} {
		if _, kept := r.facts.Address(addressOf(alice, d)); kept {
			t.Errorf("a held item at %q took a slot: only the relay's taking it does", d)
		}
	}

	t.Run("a network's new keys", func(t *testing.T) {
		over := "rate-limited: too many new keys from this network today [quota.network retry=43200]"
		home := func(seed string) policytest.Sender {
			s := policytest.NewSender(seed)
			s.Source.Network = "network:home"
			return s
		}
		r := newRelay(t, newHold(t, newKeysHeld), newQuota(t, quota.QuotaConfig{Kinds: counted,
			NewKeysPerNetworkPerDay: atMost(1)}))
		r.play(t, []step{
			{"a new key's first item from home, held", home("carol").Input(item("one", "bikes", noon), noon),
				heldNew},
			{"a second new key's, over the network's cap: refused, not held",
				home("dave").Input(item("one", "bikes", noon), noon), over},
		})
	})
}

func TestAnApprovedItemIsntCountedAgainAsItsImported(t *testing.T) {
	q := newQuota(t, quota.QuotaConfig{Kinds: counted, NewKey: &quota.NewKeyQuota{YoungerThan: days(7),
		NewPerDay: atMost(2)}, NewKeysPerNetworkPerDay: atMost(1)})
	r := newRelay(t, newHold(t, newKeysHeld), q)
	one, two := alice.Input(item("one", "bikes", noon), noon), alice.Input(item("two", "bikes", noon), noon)
	r.play(t, []step{{"a new key's item", one, heldNew}, {"and its next, the last its cap takes today", two, heldNew}})
	r.approveHeld(t, one, two)
	later := noon.Add(time.Hour)
	r.play(t, []step{
		{"approved, and imported the same day: counted as it was held", imported(one, later), ""},
		{"the other, imported with it", imported(two, later), ""},
		{"while the key's cap still counts its holds", alice.Input(item("three", "bikes", later), later),
			tightForNew("39600")},
	})
	for _, d := range []string{"one", "two"} {
		if _, kept := r.facts.Address(addressOf(alice, d)); !kept {
			t.Errorf("the imported item at %q took no slot", d)
		}
	}
}

// approveHeld approves each of ins, events the relay holds, as a moderator does, without importing them.
func (r *relay) approveHeld(t *testing.T, ins ...policy.Input) {
	t.Helper()
	for _, in := range ins {
		held, isHeld := r.facts.Holds[in.Event.ID]
		if !isHeld {
			t.Fatal("approving an event the relay doesn't hold")
		}
		held.Approved = true
		r.facts.Holds[in.Event.ID] = held
	}
}
