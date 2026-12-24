// Package chain is a relay's write policy as one pipeline: a profile's rules, run in the profile's order, deciding
// about one event at a time. The first rule that refuses, outright or in silence, decides, and the rules after it
// don't run, so a refused event never spends what a later rule counts, such as a rate's tokens. Holds collect while
// no rule refuses: an event some rule holds and none refuses is held, with every hold's reason. An event no rule
// objects to is accepted, and only then do the rules that record commit.
//
// A chain is used from one goroutine at a time, as a relay's write-policy plugin decides one event at a time: Decide,
// then Commit, then the next event's Decide, so each rule reads what the event before it committed.
//
// Level: molecule.
package chain

import (
	"slices"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
)

// Options say how a chain answers.
type Options struct {
	// RuleRefs gives a refusal's rule, field and retry to its sender, after the words, as in
	// "invalid: too large [size@content]", so a client words the refusal in its user's language and points at the
	// field. Without it, a refusal gives the words alone. A hold always gives its rule, which is how a client tells a
	// hold from a refusal.
	RuleRefs bool
}

// Chain is a profile's rules in order. Make one with New.
type Chain struct {
	rules      []policy.Rule
	committers []policy.Committer // the rules that commit, in the chain's order
	options    Options
}

// New makes the chain that runs rules in their order, answering as options say.
func New(rules []policy.Rule, options Options) (*Chain, error) {
	c := &Chain{rules: slices.Clone(rules), options: options}
	for _, r := range c.rules {
		if committer, commits := r.(policy.Committer); commits {
			c.committers = append(c.committers, committer)
		}
	}
	return c, nil
}

// Decision is what a chain decides about one event.
type Decision struct {
	// Verdict is the answer, as its sender reads it.
	policy.Verdict
	// By is the ID of the rule that decided: the one that refused, or the first that held; empty for an acceptance.
	By string
	// Holds are the reasons of every rule that held the event, in the chain's order, when the chain holds it. The
	// first is the answer.
	Holds []nostr.Reason
}

// Decide runs the chain's rules on in, reading f, and decides. Each rule reads the time from in.Now.
func (c *Chain) Decide(in policy.Input, f policy.Facts) Decision {
	var held Decision
	for _, r := range c.rules {
		v, has := r.Check(in, f)
		if !has {
			continue
		}
		switch v.Action {
		case policy.Reject, policy.ShadowReject:
			return Decision{Verdict: c.shown(v), By: r.ID()}
		case policy.Hold:
			if len(held.Holds) == 0 {
				held = Decision{Verdict: v, By: r.ID()}
			}
			held.Holds = append(held.Holds, v.Reason)
		}
	}
	if len(held.Holds) > 0 {
		return held
	}
	return Decision{Verdict: policy.Verdict{Action: policy.Accept}}
}

// shown is a refusal as its sender reads it: with its rule, field and retry only when the chain gives rule
// references.
func (c *Chain) shown(v policy.Verdict) policy.Verdict {
	if !c.options.RuleRefs {
		v.Reason = nostr.Reason{Code: v.Reason.Code, Words: v.Reason.Words}
	}
	return v
}

// Commit records what the chain decided about in, which d is the decision on, through w. An accepted event is
// recorded (FactsWriter.Accept), and then each rule that commits records what it teaches, in the chain's order. A
// held event is kept with its reasons (FactsWriter.Hold). A refused event records nothing.
func (c *Chain) Commit(in policy.Input, d Decision, w policy.FactsWriter) {
	switch d.Action {
	case policy.Accept:
		w.Accept(in)
		for _, committer := range c.committers {
			committer.Commit(in, w)
		}
	case policy.Hold:
		w.Hold(in, d.Holds)
	}
}
