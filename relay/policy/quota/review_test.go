package quota_test

import (
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/chain"
	"github.com/noidme-git/NamusKit/relay/policy/quota"
)

// A held event's review ends as a moderator decides: an approved event is imported byte for byte, and the relay's
// write policy lets it pass whether or not the import runs the policy.

func TestAnApprovedEventPassesItsHold(t *testing.T) {
	h := newHold(t, quota.HoldConfig{Kinds: counted, When: quota.HoldWhen{NewKey: &quota.NewKeyHold{
		YoungerThan: days(7)}}})
	r := newRelay(t, h)
	one, two := alice.Input(item("one", "bikes", noon), noon), alice.Input(item("two", "bikes", noon), noon)
	r.play(t, []step{{"a new key's item", one, heldNew}, {"and its next", two, heldNew}})
	for _, approved := range []policy.Input{one, two} {
		held := r.facts.Holds[approved.Event.ID]
		held.Approved = true
		r.facts.Holds[approved.Event.ID] = held
	}

	again, err := chain.New([]policy.Rule{h, refuser{d: "two"}}, chain.Options{RuleRefs: true})
	if err != nil {
		t.Fatalf("chain.New: %v", err)
	}
	r.chain = again
	later := noon.Add(time.Hour)
	r.play(t, []step{
		{"approved and imported while its key is new, which the hold would hold", imported(one, later), ""},
		{"approved, and refused by a rule the profile added since", imported(two, later),
			"blocked: refused [refuser]"},
		{"another of the key's items, which no one approved", alice.Input(item("three", "bikes", later), later),
			heldNew},
	})
	if len(r.facts.Accepted) != 1 || string(r.facts.Accepted[0].Raw) != string(one.Raw) {
		t.Errorf("accepted %d events, want the approved one alone, its bytes as they came", len(r.facts.Accepted))
	}
	if _, kept := r.facts.Holds[one.Event.ID]; kept {
		t.Error("the approved event, accepted, is still held")
	}
	if !r.facts.Approved(two.Event.ID) {
		t.Error("the refused import took the approval, which the next import needs")
	}
}
