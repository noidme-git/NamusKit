package shape

import (
	"strconv"
	"strings"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
)

// KindsOptions are the kinds rule's options, as a profile gives them:
//
//	{"accept": [1059, 21059, 10050, 5], "words": "kind {kind} is not accepted by this relay"}
//
// takes events of those four kinds, and refuses every other.
type KindsOptions struct {
	// ID names the rule in its chain; "kinds" when it's empty.
	ID string `json:"id"`
	// Accept are the kinds the relay takes.
	Accept []nostr.Kind `json:"accept"`
	// Words are the refusal's words, "{kind}" in them standing for the event's kind in decimal; empty for
	// "kind {kind} is not accepted by this relay".
	Words string `json:"words"`
}

// defaultKindsWords are a kinds refusal's words when its options give none.
const defaultKindsWords = "kind {kind} is not accepted by this relay"

// kindPlaceholder stands for the event's kind, in a kinds refusal's words.
const kindPlaceholder = "{kind}"

// kinds is the rule that takes only the kinds its options list. It refuses any other kind as blocked, with the rule
// its ID, as in "blocked: kind 1 is not accepted by this relay [kinds]".
type kinds struct {
	id     string
	accept byKind[bool]
	words  string
}

// newKinds makes a kinds rule from its options, refusing at its path each that is wrong.
func newKinds(o *profile.Options) policy.Rule {
	var options KindsOptions
	if !o.Decode(&options) {
		return nil
	}
	r := &kinds{id: or(options.ID, "kinds"), accept: byKind[bool]{}, words: or(options.Words, defaultKindsWords)}
	r.accept.list(o, "$.accept", options.Accept, true)
	if options.Words != "" {
		// Kind 1 stands for every kind here. Any kind's digits read in the words as 1's do, as a rule's, a field's or
		// a retry's, but for 0's, which no retry has: so words that read as a rule's brackets with some kind in them
		// read so with 1.
		o.Words("$.words", r.wordsFor(1))
	}
	return r
}

// ID names the rule in its chain.
func (r *kinds) ID() string {
	return r.id
}

// Check refuses an event of a kind the rule doesn't list, and has no opinion on any other event.
func (r *kinds) Check(in policy.Input, _ policy.Facts) (policy.Verdict, bool) {
	if r.accept[in.Event.Kind] {
		return policy.Verdict{}, false
	}
	return refusal(nostr.CodeBlocked, r.wordsFor(in.Event.Kind), r.id, "")
}

// wordsFor are the refusal's words for an event of kind.
func (r *kinds) wordsFor(kind nostr.Kind) string {
	return strings.ReplaceAll(r.words, kindPlaceholder, strconv.Itoa(int(kind)))
}
