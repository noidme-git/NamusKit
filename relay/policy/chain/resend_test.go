package chain_test

import (
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/chain"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
)

func TestAResentHeldEventGetsItsFirstAnswer(t *testing.T) {
	sent := time.Date(2026, 12, 24, 9, 30, 0, 0, time.UTC)
	in := policytest.NewSender("alice").Input(nostr.Event{CreatedAt: sent.Unix(), Kind: 1, Content: "a note"}, sent)
	first := nostr.Reason{Code: nostr.CodeRestricted, Words: "held for review", Rule: "hold.new-key"}
	var calls trace
	w := &writer{trace: &calls}
	w.Holds = map[string]policytest.Held{in.Event.ID: {Input: in, Reasons: []nostr.Reason{first, outlier.Reason}}}
	c := newChain(t, rules(&calls, []answer{says(refusal), says(newKey)}, 0, 1),
		chain.Options{RuleRefs: true, Held: "waiting for a moderator"})

	d := c.Decide(in, w)
	if want := (chain.Decision{Verdict: policy.Verdict{Action: policy.Hold, Reason: first}}); !equal(d, want) ||
		!d.Resent {
		t.Errorf("got %+v, want %+v, resent", d, want)
	}
	if got := d.String(); got != "restricted: held for review [hold.new-key]" {
		t.Errorf("answered %q, not the first answer byte for byte", got)
	}
	c.Commit(in, d, w)
	if len(calls.calls) != 0 {
		t.Errorf("called %q, want no rule checked and nothing recorded", calls.calls)
	}

	other := in
	other.Event.ID = "another"
	if d := c.Decide(other, w); d.Resent || d.By != "a" || !slices.Equal(calls.calls, []string{"check a"}) {
		t.Errorf("an event the relay doesn't hold: got %+v after %q, want the rules' decision", d, calls.calls)
	}
}
