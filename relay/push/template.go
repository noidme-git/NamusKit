package push

import (
	"strings"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// Version is the version of the file formats this package reads, a template set's and a profile's "v".
const Version = 1

// The longest IDs and keys a template gives, in bytes.
const (
	// maxID is the longest thread or collapse ID: APNs takes a collapse ID of up to 64 bytes.
	maxID = 64
	// maxLocKey is the longest loc-key.
	maxLocKey = 128
	// apsKey is the payload's key for the provider's own part, which no value may take.
	apsKey = "aps"
)

// TemplateSet is the templates an app's pushes may be made from, and the limits that pace them unless the app's
// profile gives its own.
type TemplateSet struct {
	// V is the file format's version: Version.
	V int `json:"v"`
	// Templates lists the templates, each under a name of its own.
	Templates []Template `json:"templates"`
	// Limits are the set's limits for every class its templates name.
	Limits ClassLimits `json:"limits"`
}

// Template is one kind of push: the headers and the fixed part of the payload the push relay makes for it, so a
// request names a template and never writes a header, a topic or a word of its own. It holds no content: a push only
// says that something is waiting, under a loc-key the app's own strings word, and the app fetches what waits.
type Template struct {
	// Name names the template, as a request names it.
	Name string `json:"name"`
	// Class is the class of push the template makes, which the limits pace and a setting may mute.
	Class string `json:"class"`
	// Flag is the pass flag that lets a sender use the template.
	Flag string `json:"flag"`
	// Push is the kind of push: an alert the person sees, or a wake for the app.
	Push PushType `json:"push"`
	// LocKey is the key of the alert's words in the app's own strings. Every alert gives one; a wake gives none.
	LocKey string `json:"locKey"`
	// Thread is where the alert's thread ID comes from, by which a device groups alerts. Every alert gives one; a
	// wake gives none.
	Thread IDRule `json:"thread"`
	// Collapse is where the push's collapse ID comes from, with which a newer push replaces an older one.
	Collapse IDRule `json:"collapse"`
	// Lifetime is the longest the provider keeps trying to deliver the push.
	Lifetime config.Duration `json:"lifetime"`
	// Priority is the provider's priority: 10 to deliver at once, 5 to save power, 1 to deliver whenever.
	Priority int `json:"priority"`
	// Sound plays the device's default sound with the alert. A passive alert has none, and a wake takes none.
	Sound bool `json:"sound"`
	// Interruption is how the alert may interrupt: passive, time-sensitive, or the default, active, when empty. A
	// wake takes none.
	Interruption Interruption `json:"interruption"`
	// ContentAvailable also wakes the app in the background as the alert comes. Only an alert takes it.
	ContentAvailable bool `json:"contentAvailable"`
	// MutableContent lets the app's notification extension open the alert before it's shown. Only an alert takes
	// it.
	MutableContent bool `json:"mutableContent"`
	// Values lists the values a request gives that the push carries beside its aps part, each under its key: IDs
	// and counts, never content.
	Values []Value `json:"values"`
	// Off keeps the template from being served unless an app's profile turns it on.
	Off bool `json:"off"`
}

// Value is one value a request gives that a push carries beside its aps part, under its own key: an opaque ID, such
// as which saved search matched, or a count, such as how many new listings did. A value is never text, so no
// content rides in a push.
type Value struct {
	// Key is the payload's key the value goes under: a name as the set's other names are, never aps.
	Key string `json:"key"`
	// Kind is what the value is.
	Kind ValueKind `json:"kind"`
}

// ValueKind is what a Value is.
type ValueKind string

const (
	// ValueID is an opaque ID: 1 to 64 ASCII letters, digits, "-" and "_".
	ValueID ValueKind = "id"
	// ValueCount is a count: a whole number, 0 or more.
	ValueCount ValueKind = "count"
)

// UnmarshalText reads a ValueKind, and refuses any other text with BadValueKind.
func (k *ValueKind) UnmarshalText(text []byte) error {
	switch kind := ValueKind(text); kind {
	case ValueID, ValueCount:
		*k = kind
		return nil
	}
	return BadValueKind
}

// Interruption is how an alert may interrupt the person: APNs's interruption level. The empty Interruption is the
// default, active: a sound, if the alert has one, and the screen lit. A critical alert, which needs Apple's leave,
// is not one a template may make.
type Interruption string

const (
	// Passive adds the alert to the list without a sound or lighting the screen.
	Passive Interruption = "passive"
	// TimeSensitive delivers the alert at once, through a focus the person has set, when they allow it.
	TimeSensitive Interruption = "time-sensitive"
)

// UnmarshalText reads an Interruption, and refuses any other text, the default's name included, with
// BadInterruption: a template leaves the field out for the default.
func (i *Interruption) UnmarshalText(text []byte) error {
	switch level := Interruption(text); level {
	case Passive, TimeSensitive:
		*i = level
		return nil
	}
	return BadInterruption
}

// PushType is the kind of push a template makes.
type PushType string

const (
	// PushAlert is an alert a person sees.
	PushAlert PushType = "alert"
	// PushVoIP is a wake for the app's call service, which shows the call itself.
	PushVoIP PushType = "voip"
)

// UnmarshalText reads a PushType, and refuses any other text with BadPushType.
func (p *PushType) UnmarshalText(text []byte) error {
	switch kind := PushType(text); kind {
	case PushAlert, PushVoIP:
		*p = kind
		return nil
	}
	return BadPushType
}

// IDRule says where a push's thread or collapse ID comes from.
type IDRule struct {
	// Rule is where the ID comes from.
	Rule Rule `json:"rule"`
	// ID is the template's own ID, for RuleServer.
	ID string `json:"id"`
	// Prefix is what an ID a request asks for must start with, for RuleAsked, or empty for any.
	Prefix string `json:"prefix"`
}

// Takes reports whether a request may ask for id under the rule: only RuleAsked takes an ID, one of 1 to 64 ASCII
// letters, digits, ".", "_" and "-" that starts with the rule's prefix. A sender checks with it that the IDs it asks
// for fit a template.
func (r IDRule) Takes(id string) bool {
	return r.Rule == RuleAsked && isID(id, maxID) && strings.HasPrefix(id, r.Prefix)
}

// Rule is where an IDRule's ID comes from.
type Rule string

const (
	// RuleAsked takes the ID the request asks for: one for each conversation, say.
	RuleAsked Rule = "asked"
	// RuleServer takes the template's own ID, and refuses a request that asks for one.
	RuleServer Rule = "server"
	// RuleNone gives the push no such ID, and refuses a request that asks for one.
	RuleNone Rule = "none"
)

// UnmarshalText reads a Rule, and refuses any other text with BadRule.
func (r *Rule) UnmarshalText(text []byte) error {
	switch rule := Rule(text); rule {
	case RuleAsked, RuleServer, RuleNone:
		*r = rule
		return nil
	}
	return BadRule
}

// ParseTemplateSet reads a template set's file. It refuses, with strict.Errors listing every refusal at its JSON
// path within the bounds a strict.Collector keeps, a file strict refuses (a template with a key it doesn't take, such
// as a body, among them), a value shaped like a key (config.InlineKey), and a set that breaks one of the format's
// rules.
func ParseTemplateSet(data []byte) (TemplateSet, error) {
	var read TemplateSet
	if err := strict.DecodeFile(data, &read, config.RefuseInlineKeys()); err != nil {
		return TemplateSet{}, err
	}
	var check checker
	read.check(&check)
	if err := check.refusals.Err(); err != nil {
		return TemplateSet{}, err
	}
	return read, nil
}

// check checks the set's templates and limits, and that the limits give every class the templates name and none
// they don't.
func (s TemplateSet) check(c *checker) {
	if s.V != Version {
		c.refuse("$.v", UnsupportedVersion)
	}
	if len(s.Templates) == 0 {
		c.refuse("$.templates", Missing)
	}
	var names []string
	for index, template := range s.Templates {
		at := "$.templates" + item(index)
		template.check(c, at)
		if c.unique(at+".name", template.Name, names) {
			names = append(names, template.Name)
		}
	}
	s.Limits.check(c, "$.limits")
	for index, template := range s.Templates {
		if template.Class != "" && s.Limits.classLimit(template.Class) < 0 {
			c.refuse("$.templates"+item(index)+".class", UnlimitedClass)
		}
	}
	s.Limits.checkClasses(c, "$.limits", s.Templates)
}

// check checks one template, at its JSON path. An alert gives a loc-key and a thread, and a passive one no sound; a
// wake gives none of an alert's fields.
func (t Template) check(c *checker, at string) {
	c.name(at+".name", t.Name)
	c.name(at+".class", t.Class)
	c.name(at+".flag", t.Flag)
	switch t.Push {
	case "":
		c.refuse(at+".push", Missing)
	case PushAlert:
		if c.required(at+".locKey", t.LocKey) && !isID(t.LocKey, maxLocKey) {
			c.refuse(at+".locKey", BadLocKey)
		}
		if t.Thread == (IDRule{}) {
			c.refuse(at+".thread", Missing)
		} else {
			t.Thread.check(c, at+".thread")
		}
		if t.Interruption == Passive && t.Sound {
			c.refuse(at+".sound", NotTaken)
		}
	case PushVoIP:
		for _, field := range []struct {
			name  string
			given bool
		}{{".locKey", t.LocKey != ""}, {".thread", t.Thread != (IDRule{})}, {".sound", t.Sound},
			{".interruption", t.Interruption != ""}, {".contentAvailable", t.ContentAvailable},
			{".mutableContent", t.MutableContent}} {
			if field.given {
				c.refuse(at+field.name, NotTaken)
			}
		}
	}
	if t.Collapse == (IDRule{}) {
		c.refuse(at+".collapse", Missing)
	} else {
		t.Collapse.check(c, at+".collapse")
	}
	if time.Duration(t.Lifetime) <= 0 {
		c.refuse(at+".lifetime", BadSpan)
	}
	if t.Priority != 10 && t.Priority != 5 && t.Priority != 1 {
		c.refuse(at+".priority", BadPriority)
	}
	var keys []string
	for index, value := range t.Values {
		path := at + ".values" + item(index)
		c.name(path+".key", value.Key)
		if value.Key == apsKey {
			c.refuse(path+".key", ReservedKey)
		} else if c.unique(path+".key", value.Key, keys) {
			keys = append(keys, value.Key)
		}
		if value.Kind == "" {
			c.refuse(path+".kind", Missing)
		}
	}
}

// check checks an ID rule: a server rule gives its ID, an asked rule may give a prefix, and no rule gives neither.
func (r IDRule) check(c *checker, at string) {
	switch r.Rule {
	case "":
		c.refuse(at+".rule", Missing)
	case RuleServer:
		if c.required(at+".id", r.ID) && !isID(r.ID, maxID) {
			c.refuse(at+".id", BadID)
		}
	case RuleAsked:
		if r.ID != "" {
			c.refuse(at+".id", NotTaken)
		}
		if r.Prefix != "" && !isID(r.Prefix, maxID-1) {
			c.refuse(at+".prefix", BadID)
		}
	case RuleNone:
		if r.ID != "" {
			c.refuse(at+".id", NotTaken)
		}
	}
	if r.Prefix != "" && r.Rule != RuleAsked {
		c.refuse(at+".prefix", NotTaken)
	}
}
