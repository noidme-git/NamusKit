package access

import "github.com/noidme-git/NamusKit/relay/strict"

// What the rules' constructors refuse options with, each at its option's path, beside strict's, config's and
// profile's own problems. None repeats a value.
const (
	// NoKinds is a floor or a list of authors with no kinds to read.
	NoKinds strict.Problem = "no kinds"
	// NoFloors is a pow rule with no floors, which would ask no work of any event.
	NoFloors strict.Problem = "no floors: a pow rule asks work of some kinds"
	// BadBits is a floor's bits that aren't from 1 to 256, the most leading zero bits an ID has.
	BadBits strict.Problem = "bits that aren't from 1 to 256"
	// BadAge is a band of keys' ages that isn't longer than no time.
	BadAge strict.Problem = "an age that isn't longer than no time"
	// NoAuthors is an authors rule with no lists of authors, which would take every event.
	NoAuthors strict.Problem = "no lists: an authors rule names the authors of some kinds"
	// AllowOrDeny is a list of authors that doesn't either allow or deny its keys: it names both, or neither.
	AllowOrDeny strict.Problem = "a list that doesn't either allow or deny"
	// BadKey is a list of keys with a value that isn't a public key: 64 lowercase hex digits.
	BadKey strict.Problem = "a list with a value that isn't a key: 64 lowercase hex digits"
	// BadTag is a tag with no name, which no tag has.
	BadTag strict.Problem = "a tag with no name"
)
