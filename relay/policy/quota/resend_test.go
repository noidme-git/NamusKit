package quota_test

import (
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/chain"
	"github.com/noidme-git/NamusKit/relay/policy/quota"
)

func TestAResentHeldEventGetsItsFirstAnswerByteForByte(t *testing.T) {
	h := newHold(t, quota.HoldConfig{Kinds: counted, When: quota.HoldWhen{NewKey: &quota.NewKeyHold{
		YoungerThan: days(7)}}})
	r := newRelay(t, h)
	held := alice.Input(item("one", "bikes", noon), noon)
	r.play(t, []step{{"a new key's item", held, heldNew}})
	resent := held
	resent.Received, resent.Now = noon.Add(8*24*time.Hour), noon.Add(8*24*time.Hour)
	r.play(t, []step{{"resent once its key is old, which the hold wouldn't hold", resent, heldNew}})

	again, err := chain.New([]policy.Rule{refuser{d: "one"}, h}, chain.Options{RuleRefs: true,
		Held: "waiting for a moderator"})
	if err != nil {
		t.Fatalf("chain.New: %v", err)
	}
	r.chain = again
	r.play(t, []step{
		{"resent to a profile with other words for holds, and a rule that refuses it", resent, heldNew},
		{"while the item's next version meets that profile", alice.Input(item("one", "bikes", noon.Add(time.Second)),
			noon.Add(time.Second)), "blocked: refused [refuser]"},
	})
	if len(r.facts.Accepted) != 0 || len(r.facts.Holds) != 1 || string(r.facts.Holds[held.Event.ID].Input.Raw) !=
		string(held.Raw) {
		t.Errorf("accepted %d, holding %d: a resend records nothing", len(r.facts.Accepted), len(r.facts.Holds))
	}
}
