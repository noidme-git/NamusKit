package chain_test

import (
	"errors"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/chain"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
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

// holdCommitting is a fake rule that commits, and also commits what a held event teaches, recording each commit.
type holdCommitting struct {
	committing
}

func (c holdCommitting) CommitHold(policy.Input, policy.FactsWriter) {
	c.trace.add("commit hold " + c.id)
}

// writer is policytest's Facts, knowing nothing, with each write recorded into a trace, in order with the fake rules'
// checks and commits.
type writer struct {
	policytest.Facts
	trace *trace
	held  [][]nostr.Reason
}

func (w *writer) Accept(policy.Input)                           { w.trace.add("accept") }
func (w *writer) SetAddress(nostr.Address, policy.AddressFacts) { w.trace.add("set address") }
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

func TestDecideHeldWords(t *testing.T) {
	inOtherWords := policy.Verdict{Action: policy.Hold, Reason: nostr.Reason{Code: nostr.CodeRestricted,
		Words: "a rule's own words", Rule: "hold.price"}}
	tests := []struct {
		name    string
		options chain.Options
		want    chain.Decision
	}{
		{"every hold is in the chain's words", chain.Options{Held: "waiting for a moderator"},
			chain.Decision{By: "a",
				Verdict: policy.Verdict{Action: policy.Hold, Reason: nostr.Reason{Code: nostr.CodeRestricted,
					Words: "waiting for a moderator", Rule: "hold.new-key"}},
				Holds: []nostr.Reason{
					{Code: nostr.CodeRestricted, Words: "waiting for a moderator", Rule: "hold.new-key"},
					{Code: nostr.CodeRestricted, Words: "waiting for a moderator", Rule: "hold.price"}}}},
		{"every hold is in the default words when the chain gives none", chain.Options{},
			chain.Decision{By: "a", Verdict: policy.HoldFor("new-key"),
				Holds: []nostr.Reason{policy.HoldFor("new-key").Reason, policy.HoldFor("price").Reason}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			var calls trace
			c := newChain(t, rules(&calls, []answer{says(policy.HoldFor("new-key")), says(inOtherWords)}),
				test.options)
			if got := c.Decide(policy.Input{}, &writer{trace: &calls}); !equal(got, test.want) {
				t.Errorf("got %+v, want %+v", got, test.want)
			}
		})
	}
}

func TestDecideHoldGivesItsRuleAlone(t *testing.T) {
	withMore := policy.Verdict{Action: policy.Hold, Reason: nostr.Reason{Code: nostr.CodeRestricted,
		Words: policy.DefaultHeldWords, Rule: "hold.price", Field: "price", Retry: time.Minute}}
	alone := nostr.Reason{Code: nostr.CodeRestricted, Words: policy.DefaultHeldWords, Rule: "hold.price"}
	tests := []struct {
		name     string
		ruleRefs bool
	}{
		{"with rule references, a hold gives no field and no retry", true},
		{"without them, a hold gives its rule and no more", false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			var calls trace
			c := newChain(t, rules(&calls, []answer{says(withMore)}), chain.Options{RuleRefs: test.ruleRefs})
			got := c.Decide(policy.Input{}, &writer{trace: &calls})
			want := chain.Decision{Verdict: policy.Verdict{Action: policy.Hold, Reason: alone}, By: "a",
				Holds: []nostr.Reason{alone}}
			if !equal(got, want) || got.String() != "restricted: held for review [hold.price]" {
				t.Errorf("got %+v (%q), want %+v", got, got.String(), want)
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
	return a.Verdict == b.Verdict && a.By == b.By && a.Failed == b.Failed && slices.Equal(a.Holds, b.Holds)
}

// panicking is a fake rule that panics, with the event's text, on an event whose kind is 7; and, as a committer,
// panics on every commit.
type panicking struct {
	id    string
	trace *trace
}

func (p panicking) ID() string {
	return p.id
}

func (p panicking) Check(in policy.Input, _ policy.Facts) (policy.Verdict, bool) {
	p.trace.add("check " + p.id)
	if in.Event.Kind == 7 {
		panic("cannot read " + in.Event.Content)
	}
	return policy.Verdict{}, false
}

func (p panicking) Commit(policy.Input, policy.FactsWriter) {
	panic("cannot commit")
}

func (p panicking) CommitHold(policy.Input, policy.FactsWriter) {
	panic("cannot commit a hold")
}

// secretText is an event's text that no answer may repeat.
const secretText = "words only this event holds"

func TestDecideFailure(t *testing.T) {
	failedWithRule := "error: the relay's write policy failed [b]"
	tests := []struct {
		name    string
		second  policy.Rule
		options chain.Options
		want    string
	}{
		{"a panic refuses the one event, naming the rule", nil, chain.Options{RuleRefs: true}, failedWithRule},
		{"a panic gives the words alone without rule references", nil, chain.Options{},
			"error: the relay's write policy failed"},
		{"a panic gives the profile's words", nil, chain.Options{RuleRefs: true, Failed: "try again later"},
			"error: try again later [b]"},
		{"a verdict of no action fails as a panic does",
			rule{id: "b", verdict: policy.Verdict{}, has: true}, chain.Options{RuleRefs: true}, failedWithRule},
		{"a refusal that says the relay has the event fails",
			rule{id: "b", has: true, verdict: policy.Verdict{Action: policy.Reject,
				Reason: nostr.Reason{Code: nostr.CodeDuplicate, Words: "have it"}}},
			chain.Options{RuleRefs: true}, failedWithRule},
		{"a hold a client can't read fails",
			rule{id: "b", has: true, verdict: policy.Verdict{Action: policy.Hold,
				Reason: nostr.Reason{Code: nostr.CodeRestricted, Words: "wait"}}},
			chain.Options{RuleRefs: true}, failedWithRule},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			var calls trace
			second := test.second
			if second == nil {
				second = panicking{id: "b", trace: &calls}
			} else {
				r := second.(rule)
				r.trace = &calls
				second = r
			}
			made := []policy.Rule{
				rule{id: "a", verdict: newKey, has: true, trace: &calls},
				second,
				rule{id: "c", trace: &calls},
			}
			c := newChain(t, made, test.options)
			w := &writer{trace: &calls}
			failing := policy.Input{Event: nostr.Event{Kind: 7, Content: secretText}}

			got := c.Decide(failing, w)
			if got.Action != policy.Reject || got.String() != test.want || got.By != "b" || !got.Failed {
				t.Errorf("got %+v (%q), want a failure by b, %q", got, got.String(), test.want)
			}
			if got.Holds != nil {
				t.Errorf("held %v, want no holds once a rule fails", got.Holds)
			}
			if slices.Contains(calls.calls, "check c") {
				t.Errorf("checked %q, want no rule after the one that failed", calls.calls)
			}

			calls.calls = nil
			c.Commit(failing, got, w)
			if len(calls.calls) > 0 {
				t.Errorf("recorded %q for a failed event, want nothing", calls.calls)
			}
		})
	}
}

// Failure is the answer to an event no rule could decide on, as when its relay's request can't be read: the chain's
// failure words, naming no rule, whether or not the chain gives rule references.
func TestFailure(t *testing.T) {
	tests := []struct {
		name    string
		options chain.Options
		want    string
	}{
		{"the default words", chain.Options{}, "error: the relay's write policy failed"},
		{"the default words, though the chain gives rule references", chain.Options{RuleRefs: true},
			"error: the relay's write policy failed"},
		{"the profile's words", chain.Options{RuleRefs: true, Failed: "try again later"}, "error: try again later"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			var calls trace
			c := newChain(t, rules(&calls, []answer{silent, says(refusal)}), test.options)
			got := c.Failure()
			if got.Action != policy.Reject || got.String() != test.want || got.Reason.Rule != "" {
				t.Errorf("got %+v (%q), want a refusal %q naming no rule", got, got.String(), test.want)
			}
			if got.Validate() != nil {
				t.Errorf("got %+v, which its sender would misread", got)
			}
			if len(calls.calls) > 0 {
				t.Errorf("checked %q, want no rule run", calls.calls)
			}
		})
	}
}

// RuleIDs are the IDs of the chain's rules in the order they run, as a refusal's By names them, so a relay names its
// counts by them.
func TestRuleIDs(t *testing.T) {
	var calls trace
	c := newChain(t, rules(&calls, []answer{silent, says(refusal), silent}), chain.Options{})
	if got, want := c.RuleIDs(), []string{"a", "b", "c"}; !slices.Equal(got, want) {
		t.Errorf("got %q, want %q", got, want)
	}
	given := c.RuleIDs()
	given[0] = "z"
	if got := c.RuleIDs()[0]; got != "a" {
		t.Errorf("after the IDs it gave changed, the first is %q, want a", got)
	}
}

func TestDecideAfterFailure(t *testing.T) {
	var calls trace
	c := newChain(t, []policy.Rule{panicking{id: "a", trace: &calls}, rule{id: "b", trace: &calls}},
		chain.Options{RuleRefs: true})
	w := &writer{trace: &calls}
	if first := c.Decide(policy.Input{Event: nostr.Event{Kind: 7, Content: secretText}}, w); !first.Failed {
		t.Fatalf("got %+v, want a failure", first)
	}
	calls.calls = nil
	next := c.Decide(policy.Input{Event: nostr.Event{Kind: 1, Content: secretText}}, w)
	if !equal(next, chain.Decision{Verdict: accepted}) {
		t.Errorf("got %+v, want the next event accepted", next)
	}
	if want := []string{"check a", "check b"}; !slices.Equal(calls.calls, want) {
		t.Errorf("checked %q, want %q", calls.calls, want)
	}
}

func TestCommitFailure(t *testing.T) {
	var calls trace
	made := []policy.Rule{
		committing{rule{id: "a", trace: &calls}},
		panicking{id: "b", trace: &calls},
		committing{rule{id: "c", trace: &calls}},
	}
	c := newChain(t, made, chain.Options{})
	w := &writer{trace: &calls}
	d := c.Decide(policy.Input{}, w)
	calls.calls = nil
	failed := c.Commit(policy.Input{}, d, w)
	if want := []string{"b"}; !slices.Equal(failed, want) {
		t.Errorf("failed %q, want %q", failed, want)
	}
	if want := []string{"accept", "commit a", "commit c"}; !slices.Equal(calls.calls, want) {
		t.Errorf("recorded %q, want %q: a committer's panic stops no other", calls.calls, want)
	}
}

func TestCommitHeld(t *testing.T) {
	sent := time.Date(2026, 12, 24, 9, 30, 0, 0, time.UTC)
	in := policytest.NewSender("alice").Input(nostr.Event{CreatedAt: sent.Unix(), Kind: 1, Content: "a note"}, sent)
	holding := func(calls *trace, id string, a answer) policy.Rule {
		return holdCommitting{committing{rule{id: id, verdict: a.verdict, has: a.has, trace: calls}}}
	}
	tests := []struct {
		name   string
		made   func(calls *trace) []policy.Rule
		resent bool // the facts hold the event already
		want   []string
		failed []string
	}{
		{"a held event is kept, then each rule that commits holds commits, in the chain's order",
			func(calls *trace) []policy.Rule {
				return []policy.Rule{holding(calls, "a", says(newKey)), committing{rule{id: "b", trace: calls}},
					holding(calls, "c", silent)}
			}, false, []string{"hold", "commit hold a", "commit hold c"}, nil},
		{"an accepted event commits no hold",
			func(calls *trace) []policy.Rule {
				return []policy.Rule{holding(calls, "a", silent), committing{rule{id: "b", trace: calls}}}
			}, false, []string{"accept", "commit a", "commit b"}, nil},
		{"a refused event records nothing",
			func(calls *trace) []policy.Rule {
				return []policy.Rule{holding(calls, "a", says(newKey)), holding(calls, "b", says(refusal))}
			}, false, nil, nil},
		{"a held event sent again records nothing",
			func(calls *trace) []policy.Rule { return []policy.Rule{holding(calls, "a", says(newKey))} },
			true, nil, nil},
		{"a panic stops no other rule's commit of a hold",
			func(calls *trace) []policy.Rule {
				return []policy.Rule{holding(calls, "a", says(newKey)), panicking{id: "b", trace: calls},
					holding(calls, "c", silent)}
			}, false, []string{"hold", "commit hold a", "commit hold c"}, []string{"b"}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			var calls trace
			c := newChain(t, test.made(&calls), chain.Options{RuleRefs: true})
			w := &writer{trace: &calls}
			if test.resent {
				w.Holds = map[string]policytest.Held{in.Event.ID: {Input: in, Reasons: []nostr.Reason{newKey.Reason}}}
			}
			d := c.Decide(in, w)
			calls.calls = nil
			failed := c.Commit(in, d, w)
			if !slices.Equal(calls.calls, test.want) || !slices.Equal(failed, test.failed) {
				t.Errorf("recorded %q and failed %q, want %q and %q", calls.calls, failed, test.want, test.failed)
			}
		})
	}
}

func TestNewRefuses(t *testing.T) {
	named := func(ids ...string) []policy.Rule {
		made := make([]policy.Rule, len(ids))
		for index, id := range ids {
			made[index] = rule{id: id}
		}
		return made
	}
	tests := []struct {
		name    string
		rules   []policy.Rule
		options chain.Options
		want    chain.Errors
	}{
		{"an ID in capitals", named("kinds", "Dates"), chain.Options{},
			chain.Errors{{Rule: 1, Fault: chain.BadRuleID}}},
		{"no ID", named(""), chain.Options{}, chain.Errors{{Rule: 0, Fault: chain.BadRuleID}}},
		{"an ID with a space", named("rate limit"), chain.Options{}, chain.Errors{{Rule: 0, Fault: chain.BadRuleID}}},
		{"an ID twice", named("kinds", "dates", "kinds"), chain.Options{},
			chain.Errors{{Rule: 2, Fault: chain.RepeatedRuleID}}},
		{"failure words on two lines", named("kinds"), chain.Options{Failed: "it\nfailed"},
			chain.Errors{{Rule: -1, Fault: chain.BadFailedWords}}},
		{"failure words that end as a rule does", named("kinds"), chain.Options{Failed: "it failed [kinds]"},
			chain.Errors{{Rule: -1, Fault: chain.BadFailedWords}}},
		{"held words on two lines", named("kinds"), chain.Options{Held: "held\nfor review"},
			chain.Errors{{Rule: -1, Fault: chain.BadHeldWords}}},
		{"held words that end as a rule does", named("kinds"), chain.Options{Held: "held [hold.new-key]"},
			chain.Errors{{Rule: -1, Fault: chain.BadHeldWords}}},
		{"every fault at once, in order", named("A", "b", "b"), chain.Options{Failed: "\t", Held: "\n"},
			chain.Errors{{Rule: 0, Fault: chain.BadRuleID}, {Rule: 2, Fault: chain.RepeatedRuleID},
				{Rule: -1, Fault: chain.BadFailedWords}, {Rule: -1, Fault: chain.BadHeldWords}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			c, err := chain.New(test.rules, test.options)
			got, isErrors := errors.AsType[chain.Errors](err)
			if c != nil || !isErrors || !slices.Equal(got, test.want) {
				t.Errorf("got %v, %v, want %v", c, err, test.want)
			}
		})
	}
}
