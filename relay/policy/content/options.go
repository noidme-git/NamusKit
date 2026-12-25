package content

import (
	"strconv"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/access"
	"github.com/noidme-git/NamusKit/relay/policy/detect"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// Options are the content rule's options, as a profile gives them:
//
//	{"screen": "@lists/screen.json",
//	 "fields": [
//	   {"kinds": [30402], "content": true, "tags": ["title", "summary"], "join": true},
//	   {"kinds": [0], "metadata": ["name", "display_name", "about"]}
//	 ],
//	 "on": [
//	   {"classes": ["contact"], "action": "reject", "words": "contact details aren't allowed"},
//	   {"classes": ["reserved-name"], "action": "reject", "fields": ["name", "display_name"],
//	    "exempt": "@lists/operators"},
//	   {"classes": ["listed"], "action": "hold"},
//	   {"classes": ["watched"], "action": "flag", "clock": "standard"}
//	 ]}
//
// reads listings' descriptions, titles and summaries as one text, and profiles' names and about, with the screen in
// the list file "lists/screen.json" beside the profile; refuses the contact details it finds in them, and a reserved
// name as a profile's name unless a key in "lists/operators" wrote it; holds what it finds of the class "listed"; and
// flags what it finds of the class "watched", on the clock class "standard".
//
// The screen and the lists are read as the profile is built, so a change to them counts from the relay's next build of
// its profile.
type Options struct {
	// ID names the rule in its chain, and starts its refusals' rules; "content" when it's empty.
	ID string `json:"id"`
	// Screen names the text screen's document (package detect): a list file beside the profile. Its limits bound
	// what it reads: an event with a field longer than its maxLength, or with more findings an entry acts on than its
	// maxFindings, is held for review, so a profile gives it a maxLength that covers what its size rule lets a field
	// hold.
	Screen config.Ref `json:"screen"`
	// Fields say what the rule reads of the events of each kind. It has no opinion on an event of a kind they don't
	// list.
	Fields []KindFields `json:"fields"`
	// On says what the rule does with each class of what the screen finds; a class it doesn't name does nothing.
	On []ClassAction `json:"on"`
}

// KindFields say what the rule reads of the events of some kinds. Each part is a field, which a finding names by its
// name, read in this order:
//
//   - with Content, the event's content, as "content";
//   - the first value of each tag named in Tags, in the order Tags lists them, the tags of one name in the event's
//     order, each named as its tag;
//   - the text each key in Metadata gives in the event's content, a JSON object, in the order Metadata lists them,
//     each named as its key: each time the object gives the key, and under the key in any case, as a reader may
//     take any of them, and one folds case, and only a value that is text. The rule refuses an event whose content
//     isn't one whole JSON object, with nothing before or after it but JSON's white space, as another reader may
//     read names in it that this one doesn't.
type KindFields struct {
	// Kinds are the kinds of the events it reads; no kind is in two entries.
	Kinds []nostr.Kind `json:"kinds"`
	// Content reads the event's content.
	Content bool `json:"content"`
	// Tags are the names of the tags whose first values it reads, each one a reason can name as its field.
	Tags []string `json:"tags"`
	// Metadata are the keys of the content's JSON object whose text it reads, in any case, each one a reason can name
	// as its field, so "displayname" reads a "displayName" too. Metadata is read from the content, so an entry that
	// gives it doesn't give Content.
	Metadata []string `json:"metadata"`
	// Join reads the fields as one text, each after a line break (detect.Screen.FindJoined), so what a person splits
	// between fields, such as half a number in a title and half in a description, is found, at the first field it's
	// in; without it, each field is read alone.
	Join bool `json:"join"`
}

// ClassAction is what the rule does with some classes of what the screen finds.
type ClassAction struct {
	// Classes are the classes, as the screen's detectors and list entries name them, such as "contact"; no class is in
	// two entries, and none takes the name of one of the rule's own answers (ReservedClass).
	Classes []string `json:"classes"`
	// Action is what the rule does with what the screen finds of them.
	Action Action `json:"action"`
	// Words are a reject's words: "this text isn't allowed" when they're empty. No other action's words are read, so
	// no other action takes them.
	Words string `json:"words"`
	// Clock names the clock class of a flag's drafts, which says how soon a moderator must act, as the instance's
	// moderation clocks name it (contract.TicketDraft's Class). A flag needs one, and no other action takes one.
	Clock string `json:"clock"`
	// Fields are the only fields the entry reads its classes in, each one the rule reads, such as a profile's names for
	// reserved names; every field when they're left out or empty.
	Fields []string `json:"fields"`
	// Exempt names the keys whose events the entry reads as if it weren't there, such as the operators', as a list
	// names keys for every rule (access.ReadKeys); none when it's left out.
	Exempt config.Ref `json:"exempt"`
}

// Action is what the rule does with a class of what the screen finds.
type Action string

// The actions.
const (
	// Reject refuses the event as invalid, in its entry's words, with the rule "<id>.<class>" and the field.
	Reject Action = "reject"
	// Shadow refuses the event while its sender is told it was stored (policy.ShadowReject), with Reject's reason, for
	// the relay's counts.
	Shadow Action = "shadow"
	// Hold keeps the event for a moderator, with "<id>.<class>" as why (policy.HoldFor).
	Hold Action = "hold"
	// Flag accepts the event and, once its chain has, opens a ticket draft about it for a moderator.
	Flag Action = "flag"
)

// UnmarshalText reads an action, and refuses with UnknownAction any but the four, exactly as they're written.
func (a *Action) UnmarshalText(text []byte) error {
	switch action := Action(text); action {
	case Reject, Shadow, Hold, Flag:
		*a = action
		return nil
	}
	return UnknownAction
}

// defaultID names the rule when its options don't.
const defaultID = "content"

// defaultWords are a reject's words when its entry gives none.
const defaultWords = "this text isn't allowed"

// newRule makes a content rule from its options, refusing at its path each part that is wrong, with open as where its
// flags' drafts go: nil when the program takes none.
func newRule(o *profile.Options, open func(contract.TicketDraft)) policy.Rule {
	var options Options
	if !o.Decode(&options) {
		return nil
	}
	r := &rule{id: options.ID, reads: map[nostr.Kind]*reading{}, on: map[string]*classAction{}, open: open}
	if r.id == "" {
		r.id = defaultID
	}
	r.screen = readScreen(o, options.Screen)
	read := r.readFields(o, options.Fields)
	r.readActions(o, options.On, read)
	return r
}

// readScreen reads the screen the options name. It refuses, at $.screen, options that name none (NoScreen), a
// reference to no list file (profile.UnknownReference) or to a set (ScreenNotAFile), and a document package detect
// refuses, with its problem and where in the document it is.
func readScreen(o *profile.Options, screen config.Ref) *detect.Screen {
	if screen == (config.Ref{}) {
		o.Refuse("$.screen", NoScreen)
		return nil
	}
	found, isFound := o.Reference("$.screen", screen)
	switch {
	case !isFound:
		return nil
	case found.Set != "":
		o.Refuse("$.screen", ScreenNotAFile)
		return nil
	}
	read, err := detect.Read(found.Data)
	if err != nil {
		o.Refuse("$.screen", strict.Problem(err.Error())) // a problem and a JSON Pointer: no value of the document's
		return nil
	}
	return read
}

// readFields records what the rule reads of the events of each kind, from the options' entries of fields, refusing
// at its path each part that is wrong, and gives the names of every field the rule reads.
func (r *rule) readFields(o *profile.Options, entries []KindFields) map[string]bool {
	if len(entries) == 0 {
		o.Refuse("$.fields", NoFields)
	}
	everyField := map[string]bool{}
	for index, entry := range entries {
		at := "$.fields[" + strconv.Itoa(index) + "]"
		made := &reading{content: entry.Content, join: entry.Join}
		r.readKinds(o, at+".kinds", entry.Kinds, made)
		switch {
		case !entry.Content && len(entry.Tags) == 0 && len(entry.Metadata) == 0:
			o.Refuse(at, NothingRead)
		case entry.Content && len(entry.Metadata) > 0:
			o.Refuse(at, ContentAndMetadata)
		}
		read := map[string]bool{contentField: entry.Content}
		made.tags = fieldNames(o, at+".tags", entry.Tags, read)
		made.metadata = fieldNames(o, at+".metadata", entry.Metadata, read)
		for name, isRead := range read {
			everyField[name] = everyField[name] || isRead
		}
	}
	return everyField
}

// readKinds records made as what the rule reads of the events of kinds, a list at path, refusing there an empty list
// (NoKinds), and, each at its index, a kind outside 0 to 65,535 (BadKind) and one the rule's fields list already
// (RepeatedKind).
func (r *rule) readKinds(o *profile.Options, path string, kinds []nostr.Kind, made *reading) {
	if len(kinds) == 0 {
		o.Refuse(path, NoKinds)
	}
	for index, kind := range kinds {
		at := path + "[" + strconv.Itoa(index) + "]"
		_, isListed := r.reads[kind]
		switch {
		case !kind.IsValid():
			o.Refuse(at, BadKind)
		case isListed:
			o.Refuse(at, RepeatedKind)
		default:
			r.reads[kind] = made
		}
	}
}

// fieldNames gives the names of the fields a list at path names, which an entry reads beside those read gives, and
// adds each to read. It refuses, each at its index, a name a reason can't give as its field (BadField) and one the
// entry reads already (RepeatedField).
func fieldNames(o *profile.Options, path string, names []string, read map[string]bool) []string {
	var valid []string
	for index, name := range names {
		at := path + "[" + strconv.Itoa(index) + "]"
		switch {
		case !isFieldName(name):
			o.Refuse(at, BadField)
		case read[name]:
			o.Refuse(at, RepeatedField)
		default:
			read[name] = true
			valid = append(valid, name)
		}
	}
	return valid
}

// readActions records what the rule does with each class, from the options' actions, refusing at its path each part
// that is wrong; read are the names of the fields the rule reads.
func (r *rule) readActions(o *profile.Options, entries []ClassAction, read map[string]bool) {
	if len(entries) == 0 {
		o.Refuse("$.on", NoActions)
	}
	for index, entry := range entries {
		at := "$.on[" + strconv.Itoa(index) + "]"
		made := &classAction{action: entry.Action, words: defaultWords, clock: entry.Clock}
		r.readClasses(o, at+".classes", entry.Classes, made)
		switch entry.Action {
		case Reject, Shadow, Hold:
		case Flag:
			if r.open == nil {
				o.Refuse(at+".action", NoDrafts)
			}
		default:
			o.Refuse(at+".action", UnknownAction)
		}
		switch {
		case entry.Words == "":
		case entry.Action != Reject:
			o.Refuse(at+".words", WordsOnlyOnReject)
		case o.Words(at+".words", entry.Words):
			made.words = entry.Words
		}
		switch {
		case entry.Action == Flag && entry.Clock == "":
			o.Refuse(at+".clock", NoClock)
		case entry.Action != Flag && entry.Clock != "":
			o.Refuse(at+".clock", ClockOnlyOnFlag)
		case entry.Clock != "" && !isRuleName(entry.Clock):
			o.Refuse(at+".clock", BadClock)
		}
		for fieldIndex, name := range entry.Fields {
			if !read[name] {
				o.Refuse(at+".fields["+strconv.Itoa(fieldIndex)+"]", UnknownField)
				continue
			}
			if made.fields == nil {
				made.fields = map[string]bool{}
			}
			made.fields[name] = true
		}
		if entry.Exempt != (config.Ref{}) {
			made.exempt, _ = access.ReadKeys(o, at+".exempt", entry.Exempt)
		}
	}
}

// readClasses records made as what the rule does with classes, a list at path, refusing there an empty list
// (NoClasses), and, each at its index, a class a rule can't be named for (BadClass), one that takes the name of one of
// the rule's own answers (ReservedClass), and one the rule's actions name already (RepeatedClass).
func (r *rule) readClasses(o *profile.Options, path string, classes []string, made *classAction) {
	if len(classes) == 0 {
		o.Refuse(path, NoClasses)
	}
	for index, class := range classes {
		at := path + "[" + strconv.Itoa(index) + "]"
		_, isNamed := r.on[class]
		switch {
		case !isRuleName(class):
			o.Refuse(at, BadClass)
		case class == metadataReason || class == unscreenedReason:
			o.Refuse(at, ReservedClass)
		case isNamed:
			o.Refuse(at, RepeatedClass)
		default:
			r.on[class] = made
		}
	}
}

// isRuleName reports whether text can name a rule, or a part of one, as a reason writes it: lowercase letters,
// digits, "." and "-".
func isRuleName(text string) bool {
	return text != "" && (nostr.Reason{Code: nostr.CodeInvalid, Words: "x", Rule: text}).Validate() == nil
}

// isFieldName reports whether text can name a reason's field: lowercase letters, digits, "_" and "-".
func isFieldName(text string) bool {
	return text != "" && (nostr.Reason{Code: nostr.CodeInvalid, Words: "x", Rule: "x", Field: text}).Validate() == nil
}
