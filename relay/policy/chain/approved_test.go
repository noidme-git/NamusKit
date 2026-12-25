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

func TestAnApprovedEventPassesEveryHold(t *testing.T) {
	sent := time.Date(2026, 12, 24, 9, 30, 0, 0, time.UTC)
	in := policytest.NewSender("alice").Input(nostr.Event{CreatedAt: sent.Unix(), Kind: 1, Content: "a note"}, sent)
	in.Source = policy.Source{Type: policy.SourceImport} // a moderator's approval imports the held bytes
	tests := []struct {
		name     string
		answers  []answer
		want     chain.Decision
		recorded []string
	}{
		{"every rule's hold passes, and the event is accepted and committed",
			[]answer{says(newKey), silent, says(outlier)},
			chain.Decision{Verdict: accepted},
			[]string{"check a", "check b", "check c", "accept", "commit a", "commit c"}},
		{"a refusal still refuses it, and nothing is recorded",
			[]answer{says(newKey), says(refusal), says(outlier)},
			chain.Decision{Verdict: refusal, By: "b"},
			[]string{"check a", "check b"}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			var calls trace
			w := &writer{trace: &calls}
			w.Holds = map[string]policytest.Held{in.Event.ID: {Input: in, Reasons: []nostr.Reason{newKey.Reason},
				Approved: true}}
			c := newChain(t, rules(&calls, test.answers, 0, 2), chain.Options{RuleRefs: true})
			d := c.Decide(in, w)
			if !equal(d, test.want) || d.Resent {
				t.Errorf("got %+v, want %+v", d, test.want)
			}
			c.Commit(in, d, w)
			if !slices.Equal(calls.calls, test.recorded) || len(w.held) != 0 {
				t.Errorf("called %q and held %v, want %q and no hold", calls.calls, w.held, test.recorded)
			}
		})
	}
}
