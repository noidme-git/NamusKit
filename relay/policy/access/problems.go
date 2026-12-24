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
)
