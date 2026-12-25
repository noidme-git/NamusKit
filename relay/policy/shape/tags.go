package shape

import (
	"strconv"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
)

// TagsOptions are the tags rule's options, as a profile gives them:
//
//	{"shapes": [
//	  {"kinds": [1059], "tags": [{"name": "p", "required": true, "max": 1, "value": {"hex": 64}}]},
//	  {"kinds": [21059], "others": "refuse", "tags": [
//	    {"name": "p", "required": true, "max": 1, "value": {"hex": 64}},
//	    {"name": "expiration", "max": 1}
//	  ]}
//	]}
//
// takes a gift wrap only with one p tag that names its recipient's key, and one of kind 21059 only with that tag and
// at most an expiration.
type TagsOptions struct {
	// ID names the rule in its chain; "tags" when it's empty.
	ID string `json:"id"`
	// Shapes are the tags the events of each kind carry, one shape to a kind.
	Shapes []TagShape `json:"shapes"`
}

// TagShape is what the events of some kinds carry as tags: what it asks of the tags of each name it gives a rule
// for, and whether it takes tags of other names. It asks something: a rule, or that other names are refused.
type TagShape struct {
	// Kinds are the kinds the shape applies to.
	Kinds []nostr.Kind `json:"kinds"`
	// Tags are its rules, one to a name. A refusal for a missing tag names the first missing in their order.
	Tags []TagRule `json:"tags"`
	// Others says whether the events take tags of names no rule gives: "allow", as when it's empty, or "refuse".
	Others Others `json:"others"`
	// Words are its refusals' words; each left empty is the rule's own.
	Words TagsWords `json:"words"`
}

// TagRule is what a shape asks of the tags of one name. Every tag of that name counts, one with no value too.
type TagRule struct {
	// Name is the tags' name, as in "p".
	Name string `json:"name"`
	// Required asks for at least one such tag.
	Required bool `json:"required"`
	// Max is the most such tags an event may have, from 1; any number when it's left out.
	Max *int `json:"max"`
	// Value is what each such tag's value, the first after its name, must be; anything, or none, when it's left out.
	Value *ValueRule `json:"value"`
}

// Others is whether a shape takes tags of names it gives no rule for.
type Others string

// The two answers about other names.
const (
	// AllowOthers takes them, as a shape that says nothing does.
	AllowOthers Others = "allow"
	// RefuseOthers refuses an event that has one.
	RefuseOthers Others = "refuse"
)

// UnmarshalText reads "allow" or "refuse", and refuses any other text with BadOthers.
func (o *Others) UnmarshalText(text []byte) error {
	switch others := Others(text); others {
	case AllowOthers, RefuseOthers:
		*o = others
		return nil
	}
	return BadOthers
}

// TagsWords are a shape's refusals' words.
type TagsWords struct {
	// Missing refuses an event without a required tag: "a required tag is missing" when it's empty.
	Missing string `json:"missing"`
	// TooMany refuses an event with more tags of a name than its rule's max: "a tag is given too many times" when
	// it's empty.
	TooMany string `json:"tooMany"`
	// Malformed refuses a tag whose value its rule doesn't take: "a tag's value is malformed" when it's empty.
	Malformed string `json:"malformed"`
	// Other refuses a tag of a name the shape refuses: "a tag this kind doesn't take" when it's empty.
	Other string `json:"other"`
}

// The words a tags refusal gives when its shape's options give none.
const (
	defaultMissingWords   = "a required tag is missing"
	defaultTooManyWords   = "a tag is given too many times"
	defaultMalformedWords = "a tag's value is malformed"
	defaultOtherWords     = "a tag this kind doesn't take"
)

// tags is the rule that takes an event only when its tags have its kind's shape. It reads the event's tags in their
// order, and refuses as invalid at the first that breaks the shape: with "<id>.other" a tag of a name the shape
// refuses, "<id>.too-many" one past its name's max, and "<id>.malformed" one whose value its rule doesn't take. Then
// it refuses with "<id>.missing" the first required name, in the shape's order, that no tag has. A refusal about a
// name gives the name as its field, when a reason can name it (lowercase letters, digits, "_" and "-"), so a client
// points at that part of its form; a refusal about another name gives none, since the event chose that name.
type tags struct {
	id     string
	shapes byKind[*tagShape]
}

// tagShape is one of a tags rule's shapes, as it checks it.
type tagShape struct {
	rules        []tagRule
	byName       map[string]int // the index in rules of each name's rule
	refuseOthers bool
	words        TagsWords
}

// tagRule is one of a shape's rules, as it checks it.
type tagRule struct {
	field    string // the name, when a reason can name it; empty otherwise
	required bool
	max      int        // 0 for any number
	value    *valueRule // nil for anything
}

// newTags makes a tags rule from its options, refusing at its path each that is wrong.
func newTags(o *profile.Options) policy.Rule {
	var options TagsOptions
	if !o.Decode(&options) {
		return nil
	}
	if len(options.Shapes) == 0 {
		o.Refuse("$.shapes", NoShapes)
	}
	r := &tags{id: or(options.ID, "tags"), shapes: byKind[*tagShape]{}}
	for index, given := range options.Shapes {
		at := "$.shapes[" + strconv.Itoa(index) + "]"
		s := &tagShape{byName: map[string]int{}, refuseOthers: given.Others == RefuseOthers}
		r.shapes.list(o, at+".kinds", given.Kinds, s)
		if len(given.Tags) == 0 && !s.refuseOthers {
			o.Refuse(at, NoTagRules)
		}
		for position, rule := range given.Tags {
			s.add(o, at+".tags["+strconv.Itoa(position)+"]", rule)
		}
		s.words = TagsWords{
			Missing:   wordsOr(o, at+".words.missing", given.Words.Missing, defaultMissingWords),
			TooMany:   wordsOr(o, at+".words.tooMany", given.Words.TooMany, defaultTooManyWords),
			Malformed: wordsOr(o, at+".words.malformed", given.Words.Malformed, defaultMalformedWords),
			Other:     wordsOr(o, at+".words.other", given.Words.Other, defaultOtherWords),
		}
	}
	return r
}

// add adds the shape's rule given at path under the rule's options, refusing at its path each part that is wrong: a
// tag with no name (BadTag), a name an earlier rule gives (RepeatedTag), a max below 1 (BadMax), and what
// newValueRule refuses.
func (s *tagShape) add(o *profile.Options, path string, given TagRule) {
	_, isNamed := s.byName[given.Name]
	switch {
	case given.Name == "":
		o.Refuse(path+".name", BadTag)
	case isNamed:
		o.Refuse(path+".name", RepeatedTag)
	default:
		s.byName[given.Name] = len(s.rules)
	}
	made := tagRule{required: given.Required}
	if isFieldName(given.Name) {
		made.field = given.Name
	}
	if given.Max != nil {
		if made.max = *given.Max; made.max < 1 {
			o.Refuse(path+".max", BadMax)
		}
	}
	if given.Value != nil {
		made.value = newValueRule(o, path+".value", *given.Value)
	}
	s.rules = append(s.rules, made)
}

// isFieldName reports whether name can be a reason's field, as nostr.Reason checks one: lowercase letters, digits,
// "_" and "-".
func isFieldName(name string) bool {
	return name != "" && (nostr.Reason{Code: nostr.CodeInvalid, Words: "x", Rule: "x", Field: name}).Validate() == nil
}

// ID names the rule in its chain.
func (r *tags) ID() string {
	return r.id
}

// Check refuses an event of a kind a shape lists whose tags break the shape, and has no opinion on any other event.
func (r *tags) Check(in policy.Input, _ policy.Facts) (policy.Verdict, bool) {
	s, reads := r.shapes[in.Event.Kind]
	if !reads {
		return policy.Verdict{}, false
	}
	counts := make([]int, len(s.rules))
	for _, tag := range in.Event.Tags {
		var name string
		if len(tag) > 0 {
			name = tag[0]
		}
		index, isNamed := s.byName[name]
		if !isNamed {
			if s.refuseOthers {
				return refusal(nostr.CodeInvalid, s.words.Other, r.id+".other", "")
			}
			continue
		}
		rule := s.rules[index]
		if counts[index]++; rule.max > 0 && counts[index] > rule.max {
			return refusal(nostr.CodeInvalid, s.words.TooMany, r.id+".too-many", rule.field)
		}
		if rule.value != nil && (len(tag) < 2 || !rule.value.takes(tag[1])) {
			return refusal(nostr.CodeInvalid, s.words.Malformed, r.id+".malformed", rule.field)
		}
	}
	for index, rule := range s.rules {
		if rule.required && counts[index] == 0 {
			return refusal(nostr.CodeInvalid, s.words.Missing, r.id+".missing", rule.field)
		}
	}
	return policy.Verdict{}, false
}
