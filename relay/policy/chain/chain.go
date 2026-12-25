// Package chain is a relay's write policy as one pipeline: a profile's rules, run in the profile's order, deciding
// about one event at a time. The first rule that refuses, outright or in silence, decides, and the rules after it
// don't run, so a refused event never spends what a later rule counts, such as a rate's tokens. Holds collect while
// no rule refuses: an event some rule holds and none refuses is held, with every hold's reason, each restricted, in
// the chain's words for holds, with its rule alone. An event no rule objects to is accepted, and only then do the
// rules that record what an accepted event teaches commit; a held event is kept, and only then do the rules that
// record what a held one teaches commit. An event the relay holds for review already, sent again, gets the answer its
// sender got first, byte for byte: no rule runs, and nothing is recorded. An event a moderator approved passes every
// hold as the relay imports it, whichever rule held it first: the rules still run, so a rule that refuses it, such as
// a ban made since, still refuses it.
//
// A rule that fails, by panicking or by giving a verdict its sender would misread, refuses that one event with an
// error, as "error: the relay's write policy failed", and the chain goes on to the next event as before. A failure's
// answer names the rule, never what the rule or the event said, so it repeats nothing the event holds.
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
	// hold from a refusal, and never a field or a retry, with it or without.
	RuleRefs bool
	// Failed are the words of the error a rule's failure gives; empty for DefaultFailedWords.
	Failed string
	// Held are the words of every hold, whichever rule holds and whatever words it gave, so a held event reads the
	// same whatever held it, as "restricted: held for review [hold.new-key]", and only its rule says why; empty for
	// policy.DefaultHeldWords.
	Held string
}

// DefaultFailedWords are the words of the error a rule's failure gives when the chain's options give none.
const DefaultFailedWords = "the relay's write policy failed"

// Chain is a profile's rules in order. Make one with New.
type Chain struct {
	rules      []policy.Rule
	committers []committer // the rules that record what an accepted event teaches, in the chain's order
	holders    []committer // the rules that record what a held event teaches, in the chain's order
	options    Options
}

// committer records what an event its chain decided teaches the relay, for the rule by its ID.
type committer struct {
	id     string
	record func(policy.Input, policy.FactsWriter)
}

// New makes the chain that runs rules, none of them nil, in their order, answering as options say. It refuses, all at
// once, as Errors: a rule whose ID isn't a rule's name, or is an earlier rule's, and failure or held words a client
// can't read.
func New(rules []policy.Rule, options Options) (*Chain, error) {
	var refusals Errors
	c := &Chain{rules: slices.Clone(rules), options: options}
	seen := make(map[string]bool, len(rules))
	for index, r := range c.rules {
		id := r.ID()
		switch {
		case !isRuleName(id):
			refusals = append(refusals, Error{Rule: index, Fault: BadRuleID})
		case seen[id]:
			refusals = append(refusals, Error{Rule: index, Fault: RepeatedRuleID})
		}
		seen[id] = true
		if commits, isCommitter := r.(policy.Committer); isCommitter {
			c.committers = append(c.committers, committer{id, commits.Commit})
		}
		if commits, isHoldCommitter := r.(policy.HoldCommitter); isHoldCommitter {
			c.holders = append(c.holders, committer{id, commits.CommitHold})
		}
	}
	if options.Failed != "" && !isWords(options.Failed) {
		refusals = append(refusals, Error{Rule: -1, Fault: BadFailedWords})
	}
	if options.Held != "" && !isWords(options.Held) {
		refusals = append(refusals, Error{Rule: -1, Fault: BadHeldWords})
	}
	if len(refusals) > 0 {
		return nil, refusals
	}
	return c, nil
}

// RuleIDs are the IDs of the chain's rules, in the order they run: those a refusal's Decision.By names, so a relay
// counts its refusals by them.
func (c *Chain) RuleIDs() []string {
	ids := make([]string, len(c.rules))
	for index, r := range c.rules {
		ids[index] = r.ID()
	}
	return ids
}

// Failure is the verdict on an event the chain's policy failed to decide on before any rule could, as one whose
// request its relay's plugin couldn't read: a refusal with an error, in the chain's failure words, naming no rule, as
// "error: the relay's write policy failed". A rule's failure gives the same words, with its rule when the chain gives
// rule references.
func (c *Chain) Failure() policy.Verdict {
	return policy.Verdict{Action: policy.Reject, Reason: nostr.Reason{Code: nostr.CodeError, Words: c.failedWords()}}
}

// isWords reports whether words are one line a client reads as a reason's words, with or without a rule after them,
// which nostr.Reason checks.
func isWords(words string) bool {
	return (nostr.Reason{Code: nostr.CodeError, Words: words}).Validate() == nil
}

// isRuleName reports whether id is a rule's name as a reason writes one, which nostr.Reason checks.
func isRuleName(id string) bool {
	return id != "" && (nostr.Reason{Code: nostr.CodeError, Words: "x", Rule: id}).Validate() == nil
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
	// Failed reports that the rule By failed, by panicking or by giving a verdict its sender would misread: the
	// event is refused with an error. A relay counts its failures by it.
	Failed bool
	// Resent reports that the event is one the relay holds for review already (policy.Facts.Held), sent again. No
	// rule ran: the answer is the one its sender got first, whatever the rules and the chain's words for holds say
	// now, so the sender's client reads it as it read the first. By and Holds are empty.
	Resent bool
}

// Decide runs the chain's rules on in, reading f, and decides. Each rule reads the time from in.Now. An event the
// relay holds for review already gets the answer it got first, and no rule runs. An event a moderator approved
// (policy.Facts.Approved) passes every rule's hold, and is refused only by a rule that refuses it.
func (c *Chain) Decide(in policy.Input, f policy.Facts) Decision {
	if first, isHeld := f.Held(in.Event.ID); isHeld {
		return Decision{Verdict: policy.Verdict{Action: policy.Hold, Reason: first}, Resent: true}
	}
	var held Decision
	for _, r := range c.rules {
		v, has, panicked := check(r, in, f)
		if panicked || has && v.Validate() != nil {
			return c.failure(r)
		}
		if !has {
			continue
		}
		switch v.Action {
		case policy.Reject, policy.ShadowReject:
			return Decision{Verdict: c.shown(v), By: r.ID()}
		case policy.Hold:
			if f.Approved(in.Event.ID) {
				continue // a moderator approved this very event, so no hold holds it again
			}
			v.Reason = c.held(v.Reason.Rule)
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

// check runs one rule's Check, and reports whether it panicked. What the panic held is dropped: it may repeat what
// the event holds.
func check(r policy.Rule, in policy.Input, f policy.Facts) (v policy.Verdict, has, panicked bool) {
	defer func() {
		if recover() != nil {
			v, has, panicked = policy.Verdict{}, false, true
		}
	}()
	v, has = r.Check(in, f)
	return v, has, false
}

// failure is the decision when rule r fails: an error, naming the rule when the chain gives rule references.
func (c *Chain) failure(r policy.Rule) Decision {
	reason := nostr.Reason{Code: nostr.CodeError, Words: c.failedWords(), Rule: r.ID()}
	return Decision{Verdict: c.shown(policy.Verdict{Action: policy.Reject, Reason: reason}), By: r.ID(), Failed: true}
}

// failedWords are the words of the chain's failures: its options', or DefaultFailedWords when they give none.
func (c *Chain) failedWords() string {
	if c.options.Failed == "" {
		return DefaultFailedWords
	}
	return c.options.Failed
}

// held is the reason of a hold by rule, as every hold the chain decides reads: restricted, in the chain's words for
// holds, with the rule that says why and nothing more, whatever words, field or retry the rule's own reason gave.
func (c *Chain) held(rule string) nostr.Reason {
	words := c.options.Held
	if words == "" {
		words = policy.DefaultHeldWords
	}
	return nostr.Reason{Code: nostr.CodeRestricted, Words: words, Rule: rule}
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
// held event is kept with its reasons (FactsWriter.Hold), and then each rule that commits holds (policy.HoldCommitter)
// records what it teaches, in the chain's order. A refused event records nothing, and nor does a held event sent
// again, which the relay keeps already.
//
// A rule that panics as it records stops no other: Commit returns the IDs of those that did, in the chain's order,
// for the relay to count, and drops what their panics held. The event stays accepted, or held.
func (c *Chain) Commit(in policy.Input, d Decision, w policy.FactsWriter) (failed []string) {
	switch {
	case d.Resent: // the relay keeps it already
	case d.Action == policy.Accept:
		w.Accept(in)
		failed = record(c.committers, in, w)
	case d.Action == policy.Hold:
		w.Hold(in, d.Holds)
		failed = record(c.holders, in, w)
	}
	return failed
}

// record runs each committer's record of in, in order, and returns the IDs of those that panicked.
func record(committers []committer, in policy.Input, w policy.FactsWriter) (failed []string) {
	for _, each := range committers {
		if !each.finishes(in, w) {
			failed = append(failed, each.id)
		}
	}
	return failed
}

// finishes runs the committer's record of in, and reports whether it finished without panicking.
func (c committer) finishes(in policy.Input, w policy.FactsWriter) (finished bool) {
	defer func() {
		if recover() != nil {
			finished = false
		}
	}()
	c.record(in, w)
	return true
}
