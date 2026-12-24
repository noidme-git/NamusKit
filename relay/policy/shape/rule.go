package shape

import (
	"strconv"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
)

// largestKind is the largest kind NIP-01 has: kinds run from 0 to 65,535.
const largestKind nostr.Kind = 65535

// unlimited stands for a limit a rule's options leave out.
const unlimited = -1

// byKind maps each kind a rule's options list to what the rule makes of it. Most rules read the events of the kinds
// they list: there it's what the rule asks of that kind's events, the set of its options that lists the kind, and a
// kind it doesn't hold is one the rule has no opinion on. The kinds rule holds the kinds a relay takes, and the
// deletion rule the kinds a deletion may delete.
type byKind[S any] map[nostr.Kind]S

// list records s as what the rule asks of the events of kinds, a list at path under the rule's options, as in
// $.windows[2].kinds. It refuses, each at its path, an empty list (NoKinds), a kind outside 0 to 65,535 (BadKind) and
// a kind the rule lists already, in this list or an earlier one (RepeatedKind).
func (b byKind[S]) list(o *profile.Options, path string, kinds []nostr.Kind, s S) {
	if len(kinds) == 0 {
		o.Refuse(path, NoKinds)
	}
	for index, kind := range kinds {
		at := path + "[" + strconv.Itoa(index) + "]"
		_, isListed := b[kind]
		switch {
		case kind < 0 || kind > largestKind:
			o.Refuse(at, BadKind)
		case isListed:
			o.Refuse(at, RepeatedKind)
		default:
			b[kind] = s
		}
	}
}

// or is text, or fallback when it's empty.
func or(text, fallback string) string {
	if text == "" {
		return fallback
	}
	return text
}

// wordsOr is words, checked at path under the rule's options as a reason's words (profile.Options.Words), or
// fallback, the rule's own, when they're empty.
func wordsOr(o *profile.Options, path, words, fallback string) string {
	if words == "" {
		return fallback
	}
	o.Words(path, words)
	return words
}

// refusal is the verdict that refuses an event with code, in words, for rule, about field: a tag's name, "content",
// or empty for none.
func refusal(code nostr.Code, words, rule, field string) (policy.Verdict, bool) {
	return policy.Verdict{Action: policy.Reject,
		Reason: nostr.Reason{Code: code, Words: words, Rule: rule, Field: field}}, true
}
