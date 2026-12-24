package shape

import "github.com/noidme-git/NamusKit/relay/strict"

// What the rules' constructors refuse options with, each at its option's path, beside strict's, config's and
// profile's own problems. None repeats a value.
const (
	// NoKinds is a list of kinds with no kind in it, which would read no event.
	NoKinds strict.Problem = "no kinds"
	// BadKind is a kind outside NIP-01's 0 to 65,535, which no event has.
	BadKind strict.Problem = "a kind outside 0 to 65,535"
	// RepeatedKind is a kind a rule lists twice, in one list or in two of its sets, so the rule would be unclear
	// about what it asks of that kind's events.
	RepeatedKind strict.Problem = "a kind the rule lists twice"
	// NoWindows is a dates rule with no windows, which would read no event.
	NoWindows strict.Problem = "no windows"
	// NoDuration is a dates window that leaves out how far back or how far ahead it reaches.
	NoDuration strict.Problem = "no duration"
	// NoLimits is a size rule with no sets of limits, or a set of kinds with no limit, which would limit nothing.
	NoLimits strict.Problem = "no limits"
	// OneUnit is a length of content in no unit, or in both: it's in bytes or in code points.
	OneUnit strict.Problem = "a length in one unit: bytes or codepoints"
	// BadCount is a count below 0.
	BadCount strict.Problem = "a count below 0"
)
