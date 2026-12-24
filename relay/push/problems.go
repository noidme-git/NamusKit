package push

import "github.com/noidme-git/NamusKit/relay/strict"

// What a profile or a template set is refused with, beyond strict's and config's refusals. Each says what the value
// must be, never what it was.
const (
	// UnsupportedVersion is a "v" this package doesn't read.
	UnsupportedVersion strict.Problem = `not a version this reader takes: "v" is 1`
	// Missing is a value the file must give and doesn't.
	Missing strict.Problem = "required"
	// Repeated is a value given again where each must be different: a name, a class, or a bucket a class takes
	// from.
	Repeated strict.Problem = "given more than once"
	// NotTaken is a field the value it's given for doesn't take, such as a loc-key for a wake, or an ID for an
	// asked rule.
	NotTaken strict.Problem = "a field this value doesn't take"
	// BadName is a template's, class's, flag's, bucket's or value key's name that isn't one, as the package takes
	// them.
	BadName strict.Problem = `not a name: a lower-case ASCII letter, then letters, digits, ".", "_" and "-", up to 64`
	// BadPushType is a push type this package doesn't make.
	BadPushType strict.Problem = "not a push type: alert or voip"
	// BadLocKey is a loc-key that isn't plain.
	BadLocKey strict.Problem = `not a loc-key: 1 to 128 ASCII letters, digits, ".", "_" and "-"`
	// BadRule is an ID rule this package doesn't take.
	BadRule strict.Problem = "not a rule: asked, server or none"
	// BadID is a thread or collapse ID, or an asked ID's prefix, that isn't plain or is too long: an ID is 1 to 64
	// ASCII letters, digits, ".", "_" and "-", and a prefix leaves room for at least one more.
	BadID strict.Problem = `not an ID: 1 to 64 ASCII letters, digits, ".", "_" and "-", a prefix up to 63`
	// BadSpan is a lifetime, or a bucket's refill span, that isn't above zero.
	BadSpan strict.Problem = "not a span above zero"
	// BadPriority is a priority the provider doesn't take.
	BadPriority strict.Problem = "not a priority: 10, 5 or 1"
	// BadInterruption is an interruption level a template may not give.
	BadInterruption strict.Problem = "not an interruption level: passive or time-sensitive, or none for active"
	// ReservedKey is a value's key that the push's own aps part takes.
	ReservedKey strict.Problem = `a key the push itself takes: "aps"`
	// BadValueKind is a value's kind that isn't an ID or a count.
	BadValueKind strict.Problem = "not a value's kind: id or count"
	// BadScope is a bucket's scope that isn't one this package keeps buckets for.
	BadScope strict.Problem = "not a scope: pass or device"
	// BadCount is a bucket's burst or refill that isn't a whole number of 1 or more.
	BadCount strict.Problem = "not a count: a whole number, 1 or more"
	// UnknownBucket is a bucket a class takes from that the limits don't give.
	UnknownBucket strict.Problem = "a bucket the limits don't give"
	// UnusedBucket is a bucket no class takes from.
	UnusedBucket strict.Problem = "a bucket no class takes from"
	// UnlimitedClass is a template's class the limits don't pace.
	UnlimitedClass strict.Problem = "a class the limits don't give"
	// UnknownClass is a class the limits give that no template has.
	UnknownClass strict.Problem = "a class no template has"
	// BadTopic is a topic that isn't an app's bundle ID, such as a wake's topic, which a profile never gives.
	BadTopic strict.Problem = `not a topic: a bundle ID of ASCII letters, digits and "-" joined by dots, not ending in .voip`
	// BadEnvironment is an environment APNs doesn't have.
	BadEnvironment strict.Problem = "not an environment: production or development"
	// BadAppleID is a team or key ID that isn't one of Apple's.
	BadAppleID strict.Problem = "not one of Apple's IDs: ten upper-case ASCII letters and digits"
	// BadFlagBit is a pass flag's bit that isn't one bit of a byte.
	BadFlagBit strict.Problem = "not a flag's bit: 1, 2, 4, 8, 16, 32, 64 or 128"
	// UnusedFlag is a pass flag no template of the profile's set needs.
	UnusedFlag strict.Problem = "a flag no template of the set needs"
	// UnknownTemplate is a template to turn on that the profile's set doesn't have.
	UnknownTemplate strict.Problem = "a template the set doesn't have"
	// NotOff is a template to turn on that the profile's set has on already.
	NotOff strict.Problem = "a template the set has on already"
	// UnflaggedTemplate is a template to turn on whose flag isn't one of the profile's, so it would never be served.
	UnflaggedTemplate strict.Problem = "a template none of the profile's flags lets a sender use"
)
