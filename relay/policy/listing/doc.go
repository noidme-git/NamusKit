// Package listing holds a relay's write-policy rules for classified listings (NIP-99), each one step of a profile's
// chain (package chain), reading a listing through package nip99, as every reader of listings on the relay does:
//
//   - GeoChain takes a listing's area tags only as one place's cells, a chain from the longest cell's shortest prefix
//     the profile takes to that cell, so a listing names one place, never fifty, and never one finer than the
//     profile allows;
//   - MediaURLs takes photos only on the app's blob servers, every address a client may load for one named by its
//     hash, and no more of them than the profile allows;
//   - Catalogue takes a listing only in one leaf of the marketplace's catalogue (package catalogue), with its
//     ancestors as its topics; its labels about itself, none required, only in the catalogue's namespace, each one
//     the category takes, a price's naming only the bands its price reaches; and a spec for every attribute the
//     category requires;
//   - Price takes a listing's price only where its category takes one, in a currency and at a frequency the profile
//     takes, with no more digits before its point, nor decimals after it, than it takes, and a range's upper amount
//     (price_max) from the price's up, and holds for review a price outside the band its category expects: a band
//     says what prices usually are, so a price outside it is never refused.
//
// Each rule reads only the kinds its configuration lists, and refuses what breaks it as invalid, in its
// configuration's words or else its own neutral ones, with the rule "<id>.<why>" and the tag it read, so a client
// words the refusal in its user's language and points at the part of its form. A rule names no app: hosts, lengths,
// kinds and the catalogue are its configuration's.
//
// A program makes the rules with their New functions, or adds them to a profile's Registry with Register, so a
// profile names them with their options. The catalogue is the program's own, its catalogue in force, which it gives
// Register, never one a profile names.
//
// No I/O, no clock and no logging: a rule keeps no state between events, and reads no file.
//
// Level: molecule.
package listing

import (
	"slices"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// What every rule's constructor refuses a configuration with, each at its option's path, as a profile gives it. Each
// rule's file names the rest. None repeats a value.
const (
	// NoKinds is a rule with no kinds to read.
	NoKinds strict.Problem = "no kinds"
	// BadTag is a tag a rule can't read: for a GeoChain, one a reason can't name as its field; for a MediaURLs, one
	// other than image and imeta, or one given twice.
	BadTag strict.Problem = "a tag the rule can't read"
	// NoCatalogue is a Catalogue or a Price with no catalogue: the program has none in force.
	NoCatalogue strict.Problem = "no catalogue in force"
)

// rule is what every rule here shares: its ID, the kinds it reads, and how it refuses.
type rule struct {
	id    string
	kinds []nostr.Kind
}

// ID names the rule in its chain.
func (r rule) ID() string {
	return r.id
}

// reads reports whether the rule reads events of kind.
func (r rule) reads(kind nostr.Kind) bool {
	return slices.Contains(r.kinds, kind)
}

// refuse is the verdict that refuses an event as invalid, in words, for why, at field.
func (r rule) refuse(words, why, field string) (policy.Verdict, bool) {
	return policy.Verdict{Action: policy.Reject, Reason: nostr.Reason{Code: nostr.CodeInvalid, Words: words,
		Rule: r.id + "." + why, Field: field}}, true
}

// newRule checks what every rule's configuration gives, recording its refusals, and makes the rule, named
// fallback when id is empty.
func newRule(id, fallback string, kinds []nostr.Kind, refusals *strict.Collector) rule {
	if len(kinds) == 0 {
		refusals.Refuse("$.kinds", NoKinds)
	}
	if id == "" {
		id = fallback
	}
	return rule{id: id, kinds: slices.Clone(kinds)}
}

// or is words, or fallback when they're empty.
func or(words, fallback string) string {
	if words == "" {
		return fallback
	}
	return words
}
