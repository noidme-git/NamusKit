package gate

import (
	"maps"
	"slices"
	"strconv"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/gate/budget"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// ProfileVersion is the version of the gate's profile that ParseProfile reads: its "v".
const ProfileVersion = 1

// largestKind is the largest kind there is: NIP-01's kinds run from 0 to 65,535, as package nostr reads them.
const largestKind = 65535

// What ParseProfile refuses a profile with, beside what strict and package config refuse. Each says what the value
// must be, and never repeats it.
const (
	// UnsupportedVersion is a "v" other than ProfileVersion.
	UnsupportedVersion strict.Problem = "a version of the gate's profile this package doesn't read: 1"
	// Missing is a value the profile must give and leaves out, or gives empty.
	Missing strict.Problem = "missing: the profile must give it"
	// NotAReadWho is a read rule's who that isn't anyone, login, recipient, moderators or none.
	NotAReadWho strict.Problem = "not a who a read rule takes: anyone, login, recipient, moderators or none"
	// NotAWriteWho is a write rule's who that isn't anyone, login, author or none.
	NotAWriteWho strict.Problem = "not a who a write rule takes: anyone, login, author or none"
	// NotAnAttestMode is a write rule's attest that isn't off, log or require.
	NotAnAttestMode strict.Problem = "not an attest mode: off, log or require"
	// NotAnAttestScope is an attest scope that isn't new or all.
	NotAnAttestScope strict.Problem = "not an attest scope: new or all"
	// NoApps is a write rule that asks for an attestation, in a profile that takes one from no app.
	NoApps strict.Problem = "an attestation asked for, with no app named: name the apps in attest"
	// NoModerators is a read rule for moderators, in a profile that names no list of them.
	NoModerators strict.Problem = "moderators the profile doesn't name: name their list in moderators"
	// EmptyKinds is a rule's empty list of kinds, which decides no kind.
	EmptyKinds strict.Problem = "an empty list of kinds: leave kinds out to decide every kind"
	// KindNamedBefore is a kind an earlier rule, or the same rule, names already: the first rule that names a kind
	// decides it, so naming it again decides nothing.
	KindNamedBefore strict.Problem = "a kind named before: the first rule that names a kind decides it"
	// RuleUnreached is a rule after one that names no kinds, which decides every kind left, so no kind reaches it.
	RuleUnreached strict.Problem = "a rule no kind reaches: an earlier rule names no kinds, so it decides every kind"
	// NotAListFile is a reference to one of the profile's sets where a list file belongs.
	NotAListFile strict.Problem = "a set where a list file belongs: name a file beside the profile"
	// UnknownRefusal is words for a refusal the gate doesn't give: one neither its rules nor its budget give.
	UnknownRefusal strict.Problem = "a refusal the gate doesn't give"
	// BadWords is words a refusal can't hold: none, more than one line, or words that end as a rule's brackets do,
	// which a client would read as the rule.
	BadWords strict.Problem = "words a refusal can't hold: one line, not ending as a rule's brackets do"
)

// Profile is a gate's rules as an operator's profile gives them, in a JSON file that ParseProfile reads:
//
//	{
//	  "v": 1,
//	  "read": [{"kinds": [1059], "who": "recipient"}, {"kinds": [1984], "who": "moderators"}, {"who": "anyone"}],
//	  "enforce": true,
//	  "write": [{"kinds": [1059], "who": "login", "attest": "require"}, {"who": "author", "attest": "log"}],
//	  "exempt": "@lists/operators",
//	  "moderators": "@lists/moderators",
//	  "attest": {"scope": "new", "apps": ["ABCDE12345.org.example.app"]},
//	  "bans": "@bans",
//	  "reasons": {"ruleRefs": true},
//	  "words": {"write.author": "log in as the author to publish", "budget.values": "split the list over filters"},
//	  "budget": {"valuesPerFilter": 64, "maxLimit": 500, "geohashCells": true,
//	    "wraps": {"kinds": [1059], "perLogin": {"count": 30, "per": "1h"}}}
//	}
//
// "read" and "write" are the rules, in their order, each with the kinds it decides ("kinds" left out for every kind
// left), its who, and for a write rule, its attest mode ("off" when left out). "exempt" and "moderators" name list
// files of the operators' and moderators' keys, beside the profile, and "bans" the ban file (package bans), since a
// key is never written in a profile. "attest" names the apps whose attestations the relay takes, and which writes the
// rules' modes ask one of. "enforce", true when left out, says the gate refuses what the rules refuse; "reasons"
// says whether a refusal names its rule, as it does when left out; "words" word the refusals of the rules and of the
// budget, by their ids; and "budget" gives what each network, connection, login and device may spend, as package
// budget's Limits document their form, with every budget it leaves out off.
type Profile struct {
	// Read is who reads which kinds. Its Moderators are left empty: they're the keys of the Moderators list, which
	// the gate reads beside the profile and sets here: the one place, since ServeFilter takes them from Read.
	Read ReadPolicy
	// Write is who writes which kinds, and with what attestation. Its Operators are left empty: they're the keys of
	// the Operators list, which the gate reads beside the profile and sets here.
	Write WritePolicy
	// Enforce says the gate refuses the reads and writes the policies refuse. When it's false, the gate asks
	// connections to log in, and counts what it would refuse, refusing none of it: for a relay moving behind the
	// gate. Bans hold either way.
	Enforce bool
	// RuleRefs says a refusal names its rule, which a client words in its user's language, and a pace its retry;
	// false keeps the text a relay sent before it named its rules, its code and words alone (Reason, BudgetReason).
	RuleRefs bool
	// Words word the refusals of the rules that the profile words; the rest have the package's own.
	Words Words
	// BudgetWords word the refusals of the budget that the profile words; the rest have package budget's own.
	BudgetWords budget.Words
	// Moderators is the list file of the moderators' keys; zero when the profile names none.
	Moderators config.Target
	// Operators is the list file of the operators' keys, whose connections every write rule lets write; zero when
	// the profile names none.
	Operators config.Target
	// Bans is the ban file, as package bans reads it, which Bans and ServeFilter read; zero when the profile names
	// none.
	Bans config.Target
	// Budget is what each network, connection, login and device may spend, which package budget keeps. Its classes
	// of writes name no Recipients: those are keys, which a profile never holds, so the gate sets them, such as a
	// relay's report key, from where it keeps keys.
	Budget budget.Limits
}

// profileFile is a profile as strict reads it: what the file leaves out stays nil or zero.
type profileFile struct {
	V          int           `json:"v"`
	Read       []ReadRule    `json:"read"`
	Enforce    *bool         `json:"enforce"`
	Write      []WriteRule   `json:"write"`
	Exempt     config.Ref    `json:"exempt"`
	Moderators config.Ref    `json:"moderators"`
	Attest     *AttestPolicy `json:"attest"`
	Bans       config.Ref    `json:"bans"`
	Reasons    *struct {
		RuleRefs *bool `json:"ruleRefs"`
	} `json:"reasons"`
	Words  map[refusalID]string `json:"words"`
	Budget budget.Limits        `json:"budget"`
}

// refusalID is the id of a refusal a profile's words word, as a reason gives its rule: one of the rules' (Refusal) or
// one of the budget's (budget.Refusal).
type refusalID string

// UnmarshalText reads the id of a refusal the rules or the budget give, and refuses any other with UnknownRefusal.
func (id *refusalID) UnmarshalText(text []byte) error {
	var ofRules Refusal
	var ofBudget budget.Refusal
	if ofRules.UnmarshalText(text) != nil && ofBudget.UnmarshalText(text) != nil {
		return UnknownRefusal
	}
	*id = refusalID(text)
	return nil
}

// ParseProfile reads a gate's profile, the profile's file at scope.Profile, resolving its lists against scope. It
// refuses, with strict.Errors listing every refusal at its JSON path, a file strict refuses, a value shaped like a
// key wherever it stands (config.InlineKey), and a profile that breaks one of the format's rules: a refusal of this
// package's, nostr.OutOfRange for a kind NIP-01 doesn't have, or a budget budget.Limits.Check refuses. So a rule
// that decides nothing, or that an earlier one decides for, and a budget that paces nothing, are refused rather than
// left to surprise their operator. The format's rules are checked once strict takes the file, so a file strict
// refuses gives strict's refusals alone.
func ParseProfile(data []byte, scope config.Scope) (Profile, error) {
	var file profileFile
	if err := strict.DecodeFile(data, &file, config.RefuseInlineKeys()); err != nil {
		return Profile{}, err
	}
	var check strict.Collector
	profile := file.profile(&check, scope)
	if err := check.Err(); err != nil {
		return Profile{}, err
	}
	return profile, nil
}

// profile checks the file against the format's rules, in the order the format gives its keys, recording each
// refusal in c, and gives the profile it reads as.
func (f profileFile) profile(c *strict.Collector, scope config.Scope) Profile {
	if f.V != ProfileVersion {
		c.Refuse("$.v", UnsupportedVersion)
	}
	profile := Profile{
		Read:     ReadPolicy{Rules: f.Read},
		Write:    WritePolicy{Rules: f.Write},
		Enforce:  f.Enforce == nil || *f.Enforce,
		RuleRefs: f.Reasons == nil || f.Reasons.RuleRefs == nil || *f.Reasons.RuleRefs,
	}
	checkRules(c, "$.read", f.Read, func(at string, rule ReadRule) {
		switch rule.Who {
		case "":
			c.Refuse(at+".who", Missing)
		case AnyModerator:
			if f.Moderators == (config.Ref{}) {
				c.Refuse(at+".who", NoModerators)
			}
		case Anyone, AnyLogin, Recipient, NoOne:
		default:
			c.Refuse(at+".who", NotAReadWho)
		}
	})
	checkRules(c, "$.write", f.Write, func(at string, rule WriteRule) {
		switch rule.Who {
		case "":
			c.Refuse(at+".who", Missing)
		case Anyone, AnyLogin, Author, NoOne:
		default:
			c.Refuse(at+".who", NotAWriteWho)
		}
		switch rule.Attest {
		case "", AttestOff:
		case AttestLog, AttestRequire:
			if f.Attest == nil || len(f.Attest.Apps) == 0 {
				c.Refuse(at+".attest", NoApps)
			}
		default:
			c.Refuse(at+".attest", NotAnAttestMode)
		}
	})
	profile.Operators = listFile(c, "$.exempt", f.Exempt, scope)
	profile.Moderators = listFile(c, "$.moderators", f.Moderators, scope)
	if f.Attest != nil {
		switch f.Attest.Scope {
		case "":
			c.Refuse("$.attest.scope", Missing)
		case NewKeys, EveryConnection:
		default:
			c.Refuse("$.attest.scope", NotAnAttestScope)
		}
		if len(f.Attest.Apps) == 0 {
			c.Refuse("$.attest.apps", Missing)
		}
		profile.Write.Attest = *f.Attest
	}
	profile.Bans = listFile(c, "$.bans", f.Bans, scope)
	profile.Words, profile.BudgetWords = f.words(c)
	f.Budget.Check(c, "$.budget")
	profile.Budget = f.Budget
	return profile
}

// words gives the file's words for the rules' refusals and for the budget's, each nil when it words none, and refuses
// in c, at its path, words a refusal can't hold, as the refusal is sent in them: none, more than one line, or words a
// client would read otherwise with the reason's rule left out, such as words that end as a rule's brackets do.
func (f profileFile) words(c *strict.Collector) (ofRules Words, ofBudget budget.Words) {
	for _, id := range slices.Sorted(maps.Keys(f.Words)) {
		var reason nostr.Reason
		if _, _, isRules := Refusal(id).wording(); isRules {
			if ofRules == nil {
				ofRules = Words{}
			}
			ofRules[Refusal(id)] = f.Words[id]
			reason = ofRules.Reason(Refusal(id))
		} else {
			if ofBudget == nil {
				ofBudget = budget.Words{}
			}
			ofBudget[budget.Refusal(id)] = f.Words[id]
			reason = ofBudget.Reason(budget.Decision{Refusal: budget.Refusal(id)})
		}
		if reason.Validate() != nil || withoutReference(reason).Validate() != nil {
			c.Refuse(`$.words["`+string(id)+`"]`, BadWords)
		}
	}
	return ofRules, ofBudget
}

// checkRules checks the rules at the path at, in their order: they're given, and each kind is decided by one rule,
// with nothing after a rule that names no kinds; and then each rule's own values, with checkRule.
func checkRules[R kindRule](c *strict.Collector, at string, rules []R, checkRule func(at string, rule R)) {
	if len(rules) == 0 {
		c.Refuse(at, Missing)
		return
	}
	named := map[nostr.Kind]bool{}
	decidedAll := false
	for index, rule := range rules {
		ruleAt := at + "[" + strconv.Itoa(index) + "]"
		kinds := rule.decidedKinds()
		switch {
		case decidedAll:
			c.Refuse(ruleAt, RuleUnreached)
		case kinds == nil:
			decidedAll = true
		case len(kinds) == 0:
			c.Refuse(ruleAt+".kinds", EmptyKinds)
		}
		for place, kind := range kinds {
			kindAt := ruleAt + ".kinds[" + strconv.Itoa(place) + "]"
			switch {
			case kind < 0 || kind > largestKind:
				c.Refuse(kindAt, nostr.OutOfRange)
			case !decidedAll && named[kind]:
				c.Refuse(kindAt, KindNamedBefore)
			}
			named[kind] = true
		}
		checkRule(ruleAt, rule)
	}
}

// listFile is the list file ref names, beside the profile; zero for the zero ref. It refuses at the path at a ref that
// names one of the profile's sets.
func listFile(c *strict.Collector, at string, ref config.Ref, scope config.Scope) config.Target {
	target := scope.Resolve(ref)
	if target.Set != "" {
		c.Refuse(at, NotAListFile)
		return config.Target{}
	}
	return target
}

// Reason is the refusal r of the rules as the gate sends it under the profile: in the profile's words, or else the
// package's, and naming r as its rule unless the profile keeps the text a relay sent before it named its rules.
func (p Profile) Reason(r Refusal) nostr.Reason {
	return p.shown(p.Words.Reason(r))
}

// BudgetReason is the budget's decision d as the gate sends it under the profile: in the profile's words, or else
// package budget's, naming d's refusal as its rule and a pace's wait as its retry, unless the profile keeps the text a
// relay sent before it named its rules, which has neither. A decision that refuses nothing has no reason.
func (p Profile) BudgetReason(d budget.Decision) nostr.Reason {
	return p.shown(p.BudgetWords.Reason(d))
}

// shown is reason as the gate sends it under the profile: whole when the profile's refusals name their rules, and
// else without its reference.
func (p Profile) shown(reason nostr.Reason) nostr.Reason {
	if !p.RuleRefs {
		return withoutReference(reason)
	}
	return reason
}

// withoutReference is reason with its code and words alone, the text a relay sent before it named its rules: no
// brackets, so no rule, and no field or retry, which a reason gives only after a rule.
func withoutReference(reason nostr.Reason) nostr.Reason {
	return nostr.Reason{Code: reason.Code, Words: reason.Words}
}
