package access

import "github.com/noidme-git/NamusKit/relay/strict"

// What the rules' constructors refuse options with, each at its option's path, beside strict's, config's and
// profile's own problems. None repeats a value.
const (
	// NoKinds is a list of kinds with none in it: a floor's or a list of authors', which would read no event, or a
	// rate's, where leaving the kinds out paces every kind.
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
	// NoBuckets is a rate rule with neither a network's bucket nor a key's, which would pace nothing.
	NoBuckets strict.Problem = "no buckets: a rate rule paces each network, each key, or both"
	// BadBurst is a bucket that holds fewer than one event at once.
	BadBurst strict.Problem = "a burst below 1"
	// BadRate is a bucket that gains no events a second, or fewer than none.
	BadRate strict.Problem = "a rate a second that isn't above zero"
	// NoSources is a rate rule given no sources to pace, which would pace nothing.
	NoSources strict.Problem = "no sources: a rate rule paces events from some sources"
	// BadSource is a source the relay's plugin protocol doesn't name: IP4, IP6, Import, Stream or Sync.
	BadSource strict.Problem = "a source other than IP4, IP6, Import, Stream and Sync"
)
