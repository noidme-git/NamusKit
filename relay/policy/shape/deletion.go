package shape

import (
	"slices"
	"strconv"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
)

// DeletionOptions are the deletion rule's options, as a profile gives them:
//
//	{"targets": [30402], "requireK": true, "ownOnly": true}
//
// takes a deletion only when it names what it deletes, names in its k tags the kinds it deletes, each of them 30402,
// and names by address only its author's own. With no options, the rule asks only that a deletion names an event.
//
// A deletion's content, the reason it gives, is the size rule's to limit, as any kind's content is, so a relay
// publishes that limit with its others: {"kinds": [5], "maxContent": {"bytes": 1024}} among its limits.
type DeletionOptions struct {
	// ID names the rule in its chain; "deletion" when it's empty.
	ID string `json:"id"`
	// Targets are the kinds a deletion may name in its k tags, never 5, a deletion's own kind: NIP-09 gives a deletion
	// of a deletion no effect. The rule reads k tags only when its options give Targets or RequireK, and then takes
	// only a kind among the Targets, or any kind but 5 when they're left out.
	Targets []nostr.Kind `json:"targets"`
	// RequireK asks every deletion to name the kinds it deletes, in at least one k tag.
	RequireK bool `json:"requireK"`
	// OwnOnly asks that each address a deletion names in an a tag is its author's own, as only those are deleted
	// (NIP-09), so the relay keeps no request that does nothing. An e tag names an event only by its ID, which doesn't
	// say whose it is, so OwnOnly reads a tags alone.
	OwnOnly bool `json:"ownOnly"`
	// Words are its refusals' words; each left empty is the rule's own.
	Words DeletionWords `json:"words"`
}

// DeletionWords are a deletion rule's refusals' words.
type DeletionWords struct {
	// Empty refuses a deletion that names no event: "a deletion needs an e or a tag" when it's empty.
	Empty string `json:"empty"`
	// Foreign refuses an a tag that isn't an address of the deletion's author's: "a deletion names an address that
	// isn't its author's" when it's empty.
	Foreign string `json:"foreign"`
	// Kind refuses a k tag that names a kind the deletion may not delete: "a deletion names a kind this relay doesn't
	// delete" when it's empty.
	Kind string `json:"kind"`
	// Missing refuses a deletion without the k tag its options require: "a deletion needs a k tag" when it's empty.
	Missing string `json:"missing"`
}

// The words a deletion refusal gives when its options give none.
const (
	defaultEmptyWords       = "a deletion needs an e or a tag"
	defaultForeignWords     = "a deletion names an address that isn't its author's"
	defaultDeletedKindWords = "a deletion names a kind this relay doesn't delete"
	defaultNoKindWords      = "a deletion needs a k tag"
)

// deletionKind is the kind of a deletion, a request to delete events (NIP-09).
const deletionKind nostr.Kind = 5

// The tags in which a deletion names what it deletes: an event by its ID, an address, and the kinds it deletes. A
// refusal about one of them names it as its field.
const (
	eventField   = "e"
	addressField = "a"
	kindField    = "k"
)

// deletion is the rule that takes a deletion only when it names what it deletes, as its options ask. It reads tags as
// nostr.Event.TagValues does, so a tag with only its name names nothing, and refuses as invalid, the first fault
// first: with "<id>.empty" a deletion with no e or a tag with a value; with ownOnly, with "<id>.foreign", about the
// field "a", an a tag that isn't an address of its author's (another key's, or no address at all); with targets or
// requireK, with "<id>.kind", about "k", a k tag that names no kind it may delete; and with requireK, with
// "<id>.missing", about "k", a deletion with no k tag. It has no opinion on an event of any other kind.
//
// It reads no facts: whether the relay ever had what a deletion names doesn't matter, as a client sends its
// deletions to every relay it posted to, those it no longer uses too.
type deletion struct {
	id       string
	ownOnly  bool
	targets  byKind[bool] // nil for any kind but 5
	requireK bool
	words    DeletionWords
}

// newDeletion makes a deletion rule from its options, refusing at its path each that is wrong.
func newDeletion(o *profile.Options) policy.Rule {
	var options DeletionOptions
	if !o.Decode(&options) {
		return nil
	}
	r := &deletion{id: or(options.ID, "deletion"), ownOnly: options.OwnOnly, requireK: options.RequireK}
	if options.Targets != nil {
		if index := slices.Index(options.Targets, deletionKind); index >= 0 {
			o.Refuse("$.targets["+strconv.Itoa(index)+"]", DeletionTarget)
		}
		r.targets = byKind[bool]{}
		r.targets.list(o, "$.targets", options.Targets, true)
	}
	r.words = DeletionWords{
		Empty:   wordsOr(o, "$.words.empty", options.Words.Empty, defaultEmptyWords),
		Foreign: wordsOr(o, "$.words.foreign", options.Words.Foreign, defaultForeignWords),
		Kind:    wordsOr(o, "$.words.kind", options.Words.Kind, defaultDeletedKindWords),
		Missing: wordsOr(o, "$.words.missing", options.Words.Missing, defaultNoKindWords),
	}
	return r
}

// ID names the rule in its chain.
func (r *deletion) ID() string {
	return r.id
}

// Check refuses a deletion that names no event, or breaks what its options ask of the addresses and kinds it
// deletes, and has no opinion on any other event.
func (r *deletion) Check(in policy.Input, _ policy.Facts) (policy.Verdict, bool) {
	ev := in.Event
	if ev.Kind != deletionKind {
		return policy.Verdict{}, false
	}
	addresses := ev.TagValues(addressField)
	isForeign := func(value string) bool {
		address, err := nostr.ParseAddress(value)
		return err != nil || address.PubKey != ev.PubKey
	}
	switch {
	case len(addresses) == 0 && len(ev.TagValues(eventField)) == 0:
		return refusal(nostr.CodeInvalid, r.words.Empty, r.id+".empty", "")
	case r.ownOnly && slices.ContainsFunc(addresses, isForeign):
		return refusal(nostr.CodeInvalid, r.words.Foreign, r.id+".foreign", addressField)
	case r.targets == nil && !r.requireK:
		return policy.Verdict{}, false // its options ask nothing of k tags
	}
	kinds := ev.TagValues(kindField)
	switch {
	case slices.ContainsFunc(kinds, r.refusesKind):
		return refusal(nostr.CodeInvalid, r.words.Kind, r.id+".kind", kindField)
	case r.requireK && len(kinds) == 0:
		return refusal(nostr.CodeInvalid, r.words.Missing, r.id+".missing", kindField)
	}
	return policy.Verdict{}, false
}

// refusesKind reports whether a k tag's value names no kind a deletion may delete: it isn't a kind in decimal, as
// Nostr writes numbers in tags, or it's 5, or the options list targets and it isn't one of them. A number a Kind
// doesn't hold whole, as past 32 bits on a 32-bit build, is no kind: cut down, it would read as another.
func (r *deletion) refusesKind(value string) bool {
	number, isInteger := parseInteger(value)
	kind := nostr.Kind(number)
	switch {
	case !isInteger || int64(kind) != number || !kind.IsValid() || kind == deletionKind:
		return true
	case r.targets != nil:
		return !r.targets[kind]
	}
	return false
}
