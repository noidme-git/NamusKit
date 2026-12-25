package gate

import (
	"slices"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

// kindRule is a rule that decides some kinds: a read rule or a write rule.
type kindRule interface {
	decidedKinds() []nostr.Kind
}

// ruleFor is the index of the rule that decides kind: the first of rules that names it, or names no kinds; false for
// none.
func ruleFor[R kindRule](rules []R, kind nostr.Kind) (int, bool) {
	for index, rule := range rules {
		if decided := rule.decidedKinds(); decided == nil || slices.Contains(decided, kind) {
			return index, true
		}
	}
	return 0, false
}

// deciding gives the indexes of the rules that decide a kind among kinds, in their order, and whether a kind among
// them is one no rule decides. An empty list of kinds is every kind: then each rule that decides a kind no rule
// before it decides is among them, up to the first that names no kinds, and without that one, a kind is left
// undecided.
func deciding[R kindRule](rules []R, kinds []nostr.Kind) (indexes []int, undecided bool) {
	if len(kinds) > 0 {
		for _, kind := range kinds {
			index, decided := ruleFor(rules, kind)
			switch {
			case !decided:
				undecided = true
			case !slices.Contains(indexes, index):
				indexes = append(indexes, index)
			}
		}
		slices.Sort(indexes)
		return indexes, undecided
	}
	named := map[nostr.Kind]bool{}
	for index, rule := range rules {
		decided := rule.decidedKinds()
		if decided == nil {
			return append(indexes, index), false
		}
		decidesOne := false
		for _, kind := range decided {
			if !named[kind] {
				named[kind], decidesOne = true, true
			}
		}
		if decidesOne {
			indexes = append(indexes, index)
		}
	}
	return indexes, true
}
