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
	// NoWindows is a dates or expiry rule with no windows, which would read no event.
	NoWindows strict.Problem = "no windows"
	// NoDuration is a dates window that leaves out how far back or how far ahead it reaches.
	NoDuration strict.Problem = "no duration"
	// BadWindow is an expiry window whose max isn't after its min, which no expiration is in.
	BadWindow strict.Problem = "a max that isn't after its min"
	// NoLimits is a size rule with no sets of limits, or a set of kinds with no limit, which would limit nothing.
	NoLimits strict.Problem = "no limits"
	// OneUnit is a length of content in no unit, or in both: it's in bytes or in code points.
	OneUnit strict.Problem = "a length in one unit: bytes or codepoints"
	// BadCount is a count below 0.
	BadCount strict.Problem = "a count below 0"
	// NoShapes is a tags rule with no shapes, which would read no event.
	NoShapes strict.Problem = "no shapes"
	// NoTagRules is a shape with no rule for any tag that takes tags of any name, which would ask nothing.
	NoTagRules strict.Problem = "a shape that asks nothing of its tags"
	// BadOthers is a shape's others that aren't "allow" or "refuse".
	BadOthers strict.Problem = "others that aren't allow or refuse"
	// BadTag is a tag rule with no name, which no tag it means has.
	BadTag strict.Problem = "a tag with no name"
	// RepeatedTag is a tag rule for a name an earlier rule of its shape gives, so the shape would be unclear about
	// what it asks of that name's tags.
	RepeatedTag strict.Problem = "a tag an earlier rule of the shape names"
	// BadMax is a tag rule's max below 1.
	BadMax strict.Problem = "a max below 1"
	// NoCheck is a value rule that gives no check, which would take any value.
	NoCheck strict.Problem = "a value rule with no check"
	// BadHex is a value rule's count of hex digits below 1.
	BadHex strict.Problem = "a count of digits below 1"
	// BadRange is a value rule's range whose least is above its most, which no value is in.
	BadRange strict.Problem = "a range whose least is above its most"
	// NoValues is a value rule's list with no value in it, or a set or list file that gives none, which no value is
	// one of.
	NoValues strict.Problem = "no values"
	// BadPattern is a value rule's pattern RE2 doesn't read on its own.
	BadPattern strict.Problem = "not an RE2 pattern"
	// BadPrefix is a value rule's folder that isn't a server's folder (webfolder.Parse): a URL with a scheme and a
	// host, no user, no query and no fragment, ending in a slash, which a client reads as it's written.
	BadPrefix strict.Problem = "a prefix that isn't a server's folder, ending in a slash"
	// DeletionTarget is kind 5 among the kinds a deletion rule lets a deletion delete: a deletion's own kind, whose
	// deletion NIP-09 gives no effect, so the rule refuses it whatever its options list.
	DeletionTarget strict.Problem = "kind 5: a deletion never deletes a deletion"
)
