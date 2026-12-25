package push

import (
	"slices"
	"strings"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// The shapes of a topic and of Apple's IDs.
const (
	// maxTopic is the longest topic, in bytes.
	maxTopic = 255
	// appleIDLength is the length of a team ID and of a push key's ID.
	appleIDLength = 10
	// voipSuffix ends a wake's topic: the app's topic, then ".voip".
	voipSuffix = ".voip"
)

// AppProfile is one app's push profile: who the app is to the provider, where the team key that signs for it is
// kept, the template set its pushes are made from, and the pass flags its passes may carry. An instance lists the
// apps a push relay serves, each with its profile, so one relay serves several apps.
type AppProfile struct {
	// V is the file format's version: Version.
	V int `json:"v"`
	// ID is the app's name, as config.IsAppName takes one, which its passes and requests carry.
	ID string `json:"id"`
	// APNs is how the provider knows the app.
	APNs APNs `json:"apns"`
	// Templates names the app's template set: a file beside the profile.
	Templates config.Ref `json:"templates"`
	// Flags lists the pass flags the app's passes may carry, each with its bit. A template is served only when
	// one of them is its flag.
	Flags []Flag `json:"flags"`
	// TurnOn names the templates its set has off that the app serves, each with its flag among Flags.
	TurnOn []string `json:"turnOn"`
	// Limits are the app's own limits, which replace the template set's, or nil to keep the set's.
	Limits *ClassLimits `json:"limits"`
}

// APNs is how the Apple Push Notification service knows an app: its topic, the environment its builds use, and the
// team key that signs the relay's provider tokens, named by its secret's path and never written here.
type APNs struct {
	// Topic is the app's bundle ID, which an alert goes to.
	Topic string `json:"topic"`
	// Environment is the APNs environment the app's builds use.
	Environment Environment `json:"environment"`
	// Team is the ID of the team that owns the key.
	Team string `json:"team"`
	// KeyID is the ID of the team key.
	KeyID string `json:"keyID"`
	// Key names the secret that holds the team key.
	Key config.Secret `json:"key"`
}

// VoIPTopic is the topic a wake goes to: the app's topic, then ".voip", as APNs requires.
func (a APNs) VoIPTopic() string {
	return a.Topic + voipSuffix
}

// Environment is an APNs environment.
type Environment string

const (
	// Production is the environment of builds from the App Store and TestFlight.
	Production Environment = "production"
	// Development is the environment of builds signed for development.
	Development Environment = "development"
)

// UnmarshalText reads an Environment, and refuses any other text with BadEnvironment.
func (e *Environment) UnmarshalText(text []byte) error {
	switch environment := Environment(text); environment {
	case Production, Development:
		*e = environment
		return nil
	}
	return BadEnvironment
}

// Flag is a pass flag an app's passes may carry: its name, as templates name it, and its bit in the pass.
type Flag struct {
	// Name names the flag.
	Name string `json:"name"`
	// Bit is the flag's bit: one of 1, 2, 4, 8, 16, 32, 64 and 128.
	Bit int `json:"bit"`
}

// Pushes is what an app's pushes may be: the templates its profile serves from its set, in the set's order, and the
// limits that pace them.
type Pushes struct {
	// Templates lists the templates served: those on, or turned on, whose flag the app's passes may carry.
	Templates []Template
	// Limits are the profile's own limits, or else the set's.
	Limits ClassLimits
}

// ParseAppProfile reads an app's push profile, resolving its team key's secret against the scope the instance gives
// it. It refuses, with strict.Errors listing every refusal at its JSON path within the bounds a strict.Collector
// keeps, a file strict refuses, a value shaped like a key wherever it stands (config.InlineKey), a secret the instance
// doesn't name (config.UnknownSecret), and a profile that breaks one of the format's rules.
func ParseAppProfile(data []byte, scope config.Scope) (AppProfile, error) {
	var read AppProfile
	if err := strict.DecodeFile(data, &read, config.RefuseInlineKeys()); err != nil {
		return AppProfile{}, err
	}
	var check checker
	read.check(&check, scope)
	if err := check.refusals.Err(); err != nil {
		return AppProfile{}, err
	}
	return read, nil
}

// check checks every part of the profile against the format's rules.
func (p AppProfile) check(c *checker, scope config.Scope) {
	if p.V != Version {
		c.refuse("$.v", UnsupportedVersion)
	}
	if c.required("$.id", p.ID) && !config.IsAppName(p.ID) {
		c.refuse("$.id", config.BadAppName)
	}
	if c.required("$.apns.topic", p.APNs.Topic) && !isTopic(p.APNs.Topic) {
		c.refuse("$.apns.topic", BadTopic)
	}
	if p.APNs.Environment == "" {
		c.refuse("$.apns.environment", Missing)
	}
	if c.required("$.apns.team", p.APNs.Team) && !isAppleID(p.APNs.Team) {
		c.refuse("$.apns.team", BadAppleID)
	}
	if c.required("$.apns.keyID", p.APNs.KeyID) && !isAppleID(p.APNs.KeyID) {
		c.refuse("$.apns.keyID", BadAppleID)
	}
	if p.APNs.Key == (config.Secret{}) {
		c.refuse("$.apns.key", Missing)
	} else if _, err := scope.SecretPath(p.APNs.Key); err != nil {
		c.refuse("$.apns.key", config.UnknownSecret)
	}
	if p.Templates == (config.Ref{}) {
		c.refuse("$.templates", Missing)
	}
	if len(p.Flags) == 0 {
		c.refuse("$.flags", Missing)
	}
	var names []string
	var bits []int
	for index, flag := range p.Flags {
		at := "$.flags" + item(index)
		c.name(at+".name", flag.Name)
		if c.unique(at+".name", flag.Name, names) {
			names = append(names, flag.Name)
		}
		switch {
		case flag.Bit < 1 || flag.Bit > 128 || flag.Bit&(flag.Bit-1) != 0:
			c.refuse(at+".bit", BadFlagBit)
		case slices.Contains(bits, flag.Bit):
			c.refuse(at+".bit", Repeated)
		default:
			bits = append(bits, flag.Bit)
		}
	}
	var turned []string
	for index, name := range p.TurnOn {
		at := "$.turnOn" + item(index)
		c.name(at, name)
		if c.unique(at, name, turned) {
			turned = append(turned, name)
		}
	}
	if p.Limits != nil {
		p.Limits.check(c, "$.limits")
	}
}

// Pushes composes the profile, as ParseAppProfile read it, with the template set its Templates names: the
// templates it serves, and the limits that pace them. It refuses, with strict.Errors at the profile's JSON paths, a
// flag no template of the set needs (UnusedFlag), a template to turn on that the set doesn't have (UnknownTemplate),
// has on already (NotOff) or would never serve, its flag not one of the profile's (UnflaggedTemplate), and limits of
// the profile's own that leave a class it serves unpaced (UnlimitedClass) or give a class none of the set's templates
// has (UnknownClass).
func (p AppProfile) Pushes(set TemplateSet) (Pushes, error) {
	var c checker
	for index, flag := range p.Flags {
		if !slices.ContainsFunc(set.Templates, func(t Template) bool { return t.Flag == flag.Name }) {
			c.refuse("$.flags"+item(index)+".name", UnusedFlag)
		}
	}
	for index, name := range p.TurnOn {
		switch found := slices.IndexFunc(set.Templates, func(t Template) bool { return t.Name == name }); {
		case found < 0:
			c.refuse("$.turnOn"+item(index), UnknownTemplate)
		case !set.Templates[found].Off:
			c.refuse("$.turnOn"+item(index), NotOff)
		case !p.allows(set.Templates[found]):
			c.refuse("$.turnOn"+item(index), UnflaggedTemplate)
		}
	}
	var served []Template
	for _, template := range set.Templates {
		if (!template.Off || slices.Contains(p.TurnOn, template.Name)) && p.allows(template) {
			served = append(served, template)
		}
	}
	limits := set.Limits
	if p.Limits != nil {
		limits = *p.Limits
		if slices.ContainsFunc(served, func(t Template) bool { return limits.classLimit(t.Class) < 0 }) {
			c.refuse("$.limits.classes", UnlimitedClass)
		}
		limits.checkClasses(&c, "$.limits", set.Templates)
	}
	if err := c.refusals.Err(); err != nil {
		return Pushes{}, err
	}
	return Pushes{Templates: served, Limits: limits}, nil
}

// allows reports whether one of the profile's flags is the template's, so a sender may use it.
func (p AppProfile) allows(template Template) bool {
	return slices.ContainsFunc(p.Flags, func(f Flag) bool { return f.Name == template.Flag })
}

// isTopic reports whether text is a bundle ID that can be an app's topic: two or more elements of ASCII letters,
// digits and "-", joined by dots, 255 bytes at most, and not a wake's topic, which ends in ".voip".
func isTopic(text string) bool {
	elements := strings.Split(text, ".")
	if len(text) > maxTopic || len(elements) < 2 || strings.HasSuffix(text, voipSuffix) {
		return false
	}
	for _, element := range elements {
		if element == "" {
			return false
		}
		for _, c := range []byte(element) {
			if !(c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9' || c == '-') {
				return false
			}
		}
	}
	return true
}

// isAppleID reports whether text is one of Apple's ten-character IDs: upper-case ASCII letters and digits.
func isAppleID(text string) bool {
	if len(text) != appleIDLength {
		return false
	}
	for _, c := range []byte(text) {
		if !(c >= 'A' && c <= 'Z' || c >= '0' && c <= '9') {
			return false
		}
	}
	return true
}
