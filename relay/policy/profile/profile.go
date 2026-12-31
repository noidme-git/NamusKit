// Package profile reads a relay's write-policy profile and builds its chain. A profile is a JSON file that names the
// rules a relay runs, in the order they run, each with its options:
//
//	{
//	  "v": 1,
//	  "notes": ["the date window is a default to review"],
//	  "reasons": {"ruleRefs": true, "failed": "the relay's write policy failed", "held": "held for review"},
//	  "otherTypes": "reject",
//	  "sets": {"allowed-values": ["…"]},
//	  "rules": [
//	    {"rule": "kinds", "options": {…}},
//	    {"rule": "content", "options": {"screen": "@lists/screen.json", …}}
//	  ]
//	}
//
// Each rule's options are its own package's to define.
//
// Load reads it strictly, as package strict reads every relay file: an unknown key, a key in another case or given
// twice, a value of the wrong type, and a value shaped like a key (config.RefuseInlineKeys) are refused at their
// paths, inside a rule's options too, so a secret is named by "#secret:name" and never written in. Build makes each
// rule with the constructor its package added to a Registry, which reads the rule's options strictly and checks the
// words they give its reasons (Options.Words), and runs the rules in the profile's order (package chain). Both give
// every fault they find at once, each at its JSON path, as a strict.Errors, within strict's bounds; Build's include
// what chain.New refuses. A constructor that panics made no rule (NotMade), so Build goes on to the next, and a
// program that loads the profile again keeps the chain it had.
//
// "notes" are lines of text for whoever reads or edits the profile, such as which of its values are a template's
// defaults to review; nothing else reads them. "reasons" say how the chain answers (chain.Options): "ruleRefs" gives a
// refusal's rule, field and retry to its sender, "failed" are the words of the error a rule's failure gives, and "held"
// are the words of every hold. "otherTypes" says how the relay's write-policy plugin answers a request of a type other
// than "new", which it has no rule for (AnswersOtherTypes): "reject", the default, refuses it with the chain's failure
// words, and "silent" leaves it unanswered, the instance's choice for a relay that expects no answer. "sets" are lists
// of text a rule's options name by "@name"; "@" and a path beside the profile names a list file instead (config.Ref).
//
// It reads through the fs.FS its caller gives, and keeps no clock: a program loads a profile again when it changes,
// as package reload does, and keeps the chain it had when a new one fails to build.
//
// Level: molecule.
package profile

import (
	"encoding/json"
	"errors"
	"io/fs"
	"maps"
	"slices"
	"strconv"
	"strings"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/chain"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// What Load and Build refuse a profile with, beside strict's, config's and chain's own problems. None repeats a value.
const (
	// UnknownVersion is a profile's "v" other than 1, the one version this package reads.
	UnknownVersion strict.Problem = "a profile version other than 1"
	// BadSetName is a set's name a reference can't give, or one with a slash, which would hide the list file of that
	// path: a set's name is ASCII letters, digits, ".", "_" and "-".
	BadSetName strict.Problem = `a set's name other than ASCII letters, digits, ".", "_" and "-"`
	// NoRules is a profile that names no rule, which would accept every event.
	NoRules strict.Problem = "no rules: a profile names the rules its relay runs"
	// UnknownRule is a rule's name no package added to the Registry.
	UnknownRule strict.Problem = "a rule no package registered"
	// UnknownReference is a reference to neither a set of the profile's nor a list file beside it.
	UnknownReference strict.Problem = "a reference to no set and no list file beside the profile"
	// NotMade is a rule whose constructor made no rule from its options, and said nothing of why: it returned nil
	// with no refusal, or it panicked.
	NotMade strict.Problem = "a rule its package didn't make from these options"
	// BadWords are a rule's words that aren't one line a client reads as a reason's words (Options.Words).
	BadWords strict.Problem = "words that aren't one line a client reads as a reason's"
	// UnknownOtherTypes is an "otherTypes" other than "reject" and "silent", exactly as they're written.
	UnknownOtherTypes strict.Problem = `an "otherTypes" other than "reject" and "silent"`
)

// Profile is a profile file, as Load read it. Build makes its chain.
type Profile struct {
	fsys fs.FS
	name string
	file document
}

// document is a profile file as strict reads it.
type document struct {
	V          version              `json:"v"`
	Notes      []string             `json:"notes"`
	Reasons    reasons              `json:"reasons"`
	OtherTypes otherTypes           `json:"otherTypes"`
	Sets       map[setName][]string `json:"sets"`
	Rules      []entry              `json:"rules"`
}

// otherTypes is how a relay's write-policy plugin answers a request of a type other than "new": refusing it, as
// "reject" says or a profile that leaves it out, or leaving it unanswered, as "silent" says.
type otherTypes string

// The answers to a request of another type.
const (
	rejectOtherTypes otherTypes = "reject"
	silentOtherTypes otherTypes = "silent"
)

// UnmarshalText reads how other types are answered, and refuses with UnknownOtherTypes any but "reject" and
// "silent".
func (o *otherTypes) UnmarshalText(text []byte) error {
	switch answer := otherTypes(text); answer {
	case rejectOtherTypes, silentOtherTypes:
		*o = answer
		return nil
	}
	return UnknownOtherTypes
}

// version is a profile's format version, which Load reads only as 1.
type version int

// UnmarshalJSON reads the version, and refuses any but 1 with UnknownVersion.
func (v *version) UnmarshalJSON(data []byte) error {
	if string(data) != "1" {
		return UnknownVersion
	}
	*v = 1
	return nil
}

// setName is the name of one of a profile's sets.
type setName string

// UnmarshalText reads a set's name, and refuses with BadSetName one a reference can't give or that has a slash.
func (n *setName) UnmarshalText(text []byte) error {
	var asRef config.Ref
	if strings.Contains(string(text), "/") || asRef.UnmarshalText(append([]byte("@"), text...)) != nil {
		return BadSetName
	}
	*n = setName(text)
	return nil
}

// reasons say how the chain answers.
type reasons struct {
	RuleRefs bool   `json:"ruleRefs"`
	Failed   string `json:"failed"`
	Held     string `json:"held"`
}

// entry is one rule of a profile: its name in the Registry, and its options.
type entry struct {
	Rule    string          `json:"rule"`
	Options json.RawMessage `json:"options"`
}

// Load reads the profile file name, a path with slashes, from fsys, strictly. Its refusals are a strict.Errors; an
// error reading the file is fs.ReadFile's.
func Load(fsys fs.FS, name string) (*Profile, error) {
	data, err := fs.ReadFile(fsys, name)
	if err != nil {
		return nil, err
	}
	var file document
	if err := strict.DecodeFile(data, &file, config.RefuseInlineKeys()); err != nil {
		return nil, err
	}
	return &Profile{fsys: fsys, name: name, file: file}, nil
}

// AnswersOtherTypes reports whether the relay's write-policy plugin answers a request of a type other than "new",
// refusing it with its chain's failure words (chain.Chain.Failure), as it does unless the profile says
// "otherTypes": "silent", when it leaves the request unanswered.
func (p *Profile) AnswersOtherTypes() bool {
	return p.file.OtherTypes != silentOtherTypes
}

// faultPath is where in the profile a fault chain.New found is: the entry of the rule at fault, made from the entry
// at madeFrom[fault.Rule], or the reason words at fault.
func faultPath(fault chain.Error, madeFrom []int) string {
	switch {
	case fault.Rule >= 0:
		return "$.rules[" + strconv.Itoa(madeFrom[fault.Rule]) + "]"
	case fault.Fault == chain.BadHeldWords:
		return "$.reasons.held"
	case fault.Fault == chain.BadFailedWords:
		return "$.reasons.failed"
	}
	return "$.reasons"
}

// Deps are what Build makes a profile's chain with, beside the profile.
type Deps struct {
	// Rules makes each rule the profile names; every rule package adds its own.
	Rules *Registry
	// Secrets maps the name of each of the instance's secrets to the path of the file that holds it; nil for none.
	Secrets map[string]string
}

// Build makes the chain p describes, each rule made by the constructor deps.Rules has for its name, in p's order. It
// refuses with every fault it finds at once, as a strict.Errors.
func Build(p *Profile, deps Deps) (*chain.Chain, error) {
	var refusals strict.Collector
	sets := make(map[string][]string, len(p.file.Sets))
	for name, values := range p.file.Sets {
		sets[string(name)] = values
	}
	scope := config.Scope{Profile: p.name, Sets: slices.Sorted(maps.Keys(sets)), Secrets: deps.Secrets}
	if len(p.file.Rules) == 0 {
		refusals.Refuse("$.rules", NoRules)
	}
	var made []policy.Rule
	var madeFrom []int // for each rule made, the index of its entry in the profile
	for index, e := range p.file.Rules {
		if refusals.IsFull() {
			break
		}
		at := "$.rules[" + strconv.Itoa(index) + "]"
		construct, isRegistered := deps.Rules.constructor(e.Rule)
		if !isRegistered {
			refusals.Refuse(at+".rule", UnknownRule)
			continue
		}
		options := &Options{raw: e.Options, at: at + ".options", scope: scope, sets: sets, fsys: p.fsys,
			refusals: &refusals}
		switch r := makeRule(construct, options); {
		case options.refused:
		case r == nil:
			refusals.Refuse(at, NotMade)
		default:
			made = append(made, r)
			madeFrom = append(madeFrom, index)
		}
	}
	answers := p.file.Reasons
	c, err := chain.New(made, chain.Options{RuleRefs: answers.RuleRefs, Failed: answers.Failed, Held: answers.Held})
	faults, _ := errors.AsType[chain.Errors](err)
	for _, fault := range faults {
		refusals.Refuse(faultPath(fault, madeFrom), strict.Problem(fault.Fault))
	}
	if err := refusals.Err(); err != nil {
		return nil, err
	}
	return c, nil
}

// makeRule makes a rule from options with construct; nil when construct panics, which, like a nil it returns, says
// nothing of why. What the panic held is dropped, as a problem never repeats a value and it may.
func makeRule(construct Constructor, options *Options) (r policy.Rule) {
	defer func() {
		if recover() != nil {
			r = nil
		}
	}()
	return construct(options)
}
