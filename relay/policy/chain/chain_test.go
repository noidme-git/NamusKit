package chain_test

import (
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/chain"
)

// trace records, in order, each call the chain makes to the fakes: "check a", "commit a", "accept", "hold".
type trace struct {
	calls []string
}

func (t *trace) add(call string) {
	t.calls = append(t.calls, call)
}

// rule is a fake rule that gives one answer, or none, and records each check.
type rule struct {
	id      string
	verdict policy.Verdict
	has     bool
	trace   *trace
}

func (r rule) ID() string {
	return r.id
}

func (r rule) Check(policy.Input, policy.Facts) (policy.Verdict, bool) {
	r.trace.add("check " + r.id)
	return r.verdict, r.has
}

// committing is a fake rule that also commits, and records each commit.
type committing struct {
	rule
}

func (c committing) Commit(policy.Input, policy.FactsWriter) {
	c.trace.add("commit " + c.id)
}

// writer is a fake FactsWriter that knows nothing and records each write.
type writer struct {
	trace *trace
	held  [][]nostr.Reason
}

func (writer) FirstSeen(string) (time.Time, bool)                { return time.Time{}, false }
func (writer) Live(string, string) int                           { return 0 }
func (writer) Address(nostr.Address) (policy.AddressFacts, bool) { return policy.AddressFacts{}, false }
func (writer) Held(string) (nostr.Reason, bool)                  { return nostr.Reason{}, false }
func (writer) Bans() *bans.List                                  { return bans.Parse(nil) }
func (w *writer) Accept(policy.Input)                            { w.trace.add("accept") }
func (w *writer) SetAddress(nostr.Address, policy.AddressFacts)  { w.trace.add("set address") }
func (w *writer) Hold(_ policy.Input, reasons []nostr.Reason) {
	w.trace.add("hold")
	w.held = append(w.held, reasons)
}

// The answers the fake rules give.
var (
	refusal = policy.Verdict{Action: policy.Reject, Reason: nostr.Reason{Code: nostr.CodeBlocked,
		Words: "kind 7 is not accepted", Rule: "kinds"}}
	otherRefusal = policy.Verdict{Action: policy.Reject, Reason: nostr.Reason{Code: nostr.CodeInvalid,
		Words: "too large", Rule: "size", Field: "content"}}
	shadow = policy.Verdict{Action: policy.ShadowReject, Reason: nostr.Reason{Code: nostr.CodeBlocked,
		Words: "banned", Rule: "bans.key"}}
	slowDown = policy.Verdict{Action: policy.Reject, Reason: nostr.Reason{Code: nostr.CodeRateLimited,
		Words: "slow down", Rule: "rate.network", Retry: 3 * time.Second}}
	newKey = policy.Verdict{Action: policy.Hold, Reason: nostr.Reason{Code: nostr.CodeRestricted,
		Words: "held for review", Rule: "hold.new-key"}}
	outlier = policy.Verdict{Action: policy.Hold, Reason: nostr.Reason{Code: nostr.CodeRestricted,
		Words: "held for review", Rule: "hold.price"}}
	accepted = policy.Verdict{Action: policy.Accept}
)

// answer is a fake rule's answer: a verdict, or none.
type answer struct {
	verdict policy.Verdict
	has     bool
}

func says(v policy.Verdict) answer {
	return answer{v, true}
}

var silent = answer{}

// rules makes fake rules a, b, c… giving the answers, in order, recording into t; those at the indexes commit.
func rules(t *trace, answers []answer, committers ...int) []policy.Rule {
	made := make([]policy.Rule, len(answers))
	for index, a := range answers {
		r := rule{id: string(rune('a' + index)), verdict: a.verdict, has: a.has, trace: t}
		made[index] = r
		if slices.Contains(committers, index) {
			made[index] = committing{r}
		}
	}
	return made
}

func newChain(t *testing.T, made []policy.Rule, options chain.Options) *chain.Chain {
	t.Helper()
	c, err := chain.New(made, options)
	if err != nil {
		t.Fatal(err)
	}
	return c
}

func TestDecide(t *testing.T) {
	tests := []struct {
		name    string
		answers []answer
		want    chain.Decision
		checked []string
	}{
		{"no rule objects, so the chain accepts",
			[]answer{silent, says(accepted), silent},
			chain.Decision{Verdict: accepted},
			[]string{"check a", "check b", "check c"}},
		{"the first refusal wins, and the rules after it don't run",
			[]answer{silent, says(refusal), says(otherRefusal)},
			chain.Decision{Verdict: refusal, By: "b"},
			[]string{"check a", "check b"}},
		{"a shadow refusal wins as a refusal does",
			[]answer{says(shadow), says(refusal)},
			chain.Decision{Verdict: shadow, By: "a"},
			[]string{"check a"}},
		{"an acceptance lets no event past the rules after it",
			[]answer{says(accepted), says(refusal)},
			chain.Decision{Verdict: refusal, By: "b"},
			[]string{"check a", "check b"}},
		{"holds collect when nothing refuses, and the first is the answer",
			[]answer{says(newKey), silent, says(outlier)},
			chain.Decision{Verdict: newKey, By: "a", Holds: []nostr.Reason{newKey.Reason, outlier.Reason}},
			[]string{"check a", "check b", "check c"}},
		{"a refusal after a hold wins",
			[]answer{says(newKey), says(refusal), says(outlier)},
			chain.Decision{Verdict: refusal, By: "b"},
			[]string{"check a", "check b"}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			var calls trace
			c := newChain(t, rules(&calls, test.answers), chain.Options{RuleRefs: true})
			got := c.Decide(policy.Input{}, &writer{trace: &calls})
			if !equal(got, test.want) {
				t.Errorf("got %+v, want %+v", got, test.want)
			}
			if !slices.Equal(calls.calls, test.checked) {
				t.Errorf("checked %q, want %q", calls.calls, test.checked)
			}
		})
	}
}

func TestDecideRuleRefs(t *testing.T) {
	tests := []struct {
		name     string
		answer   policy.Verdict
		ruleRefs bool
		want     string
	}{
		{"a refusal gives its rule and field when the profile asks", otherRefusal, true,
			"invalid: too large [size@content]"},
		{"a refusal gives its retry when the profile asks", slowDown, true,
			"rate-limited: slow down [rate.network retry=3]"},
		{"a refusal gives the words alone when it doesn't", otherRefusal, false, "invalid: too large"},
		{"a refusal gives no retry when it doesn't", slowDown, false, "rate-limited: slow down"},
		{"a hold keeps its rule, which is how a client tells it from a refusal", newKey, false,
			"restricted: held for review [hold.new-key]"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			var calls trace
			c := newChain(t, rules(&calls, []answer{says(test.answer)}), chain.Options{RuleRefs: test.ruleRefs})
			got := c.Decide(policy.Input{}, &writer{trace: &calls})
			if got.String() != test.want {
				t.Errorf("got %q, want %q", got.String(), test.want)
			}
			if got.By != "a" {
				t.Errorf("by %q, want the rule's ID whatever the text gives", got.By)
			}
		})
	}
}

func TestCommit(t *testing.T) {
	tests := []struct {
		name    string
		answers []answer
		want    []string
		held    [][]nostr.Reason
	}{
		{"an accepted event is recorded, then each committer commits, in the chain's order",
			[]answer{silent, silent, silent},
			[]string{"accept", "commit a", "commit c"}, nil},
		{"a refused event records nothing",
			[]answer{silent, silent, says(refusal)}, nil, nil},
		{"a shadow-refused event records nothing",
			[]answer{says(shadow), silent, silent}, nil, nil},
		{"a held event is kept with every hold's reason, and commits nothing",
			[]answer{says(newKey), silent, says(outlier)},
			[]string{"hold"}, [][]nostr.Reason{{newKey.Reason, outlier.Reason}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			var calls trace
			c := newChain(t, rules(&calls, test.answers, 0, 2), chain.Options{RuleRefs: true})
			w := &writer{trace: &calls}
			d := c.Decide(policy.Input{}, w)
			calls.calls = nil
			c.Commit(policy.Input{}, d, w)
			if !slices.Equal(calls.calls, test.want) {
				t.Errorf("recorded %q, want %q", calls.calls, test.want)
			}
			if !slices.EqualFunc(w.held, test.held, slices.Equal) {
				t.Errorf("held %v, want %v", w.held, test.held)
			}
		})
	}
}

// equal reports whether two decisions are the same.
func equal(a, b chain.Decision) bool {
	return a.Verdict == b.Verdict && a.By == b.By && slices.Equal(a.Holds, b.Holds)
}
