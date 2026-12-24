package instance

import "github.com/noidme-git/NamusKit/relay/strict"

// The addressable kinds, as NIP-01 numbers them: an event of one is replaced by the next of its kind, author and d
// tag.
const (
	firstAddressable = 30000
	lastAddressable  = 39999
)

// What a canary listing is refused with, beyond the format's other refusals. Each says what the value must be,
// never what it was.
const (
	// NotAddressable is a canary listing's kind that isn't addressable: each run's listing replaces the last at one
	// address, so the relay keeps one.
	NotAddressable strict.Problem = "not an addressable kind: 30000 to 39999"
	// BadTag is a tag that isn't a name, then its values.
	BadTag strict.Problem = "not a tag: a name, then its values"
)

// CanaryListing is the listing a search canary lists, so the search relay has a listing of the monitor's own to
// find: of an addressable kind the search relay indexes, in a category reserved for it, which the app never shows
// people.
type CanaryListing struct {
	// Kind is the listing's kind: an addressable kind, such as NIP-99's 30402.
	Kind int `json:"kind"`
	// Category is the reserved category, which the listing gives as its t tag.
	Category string `json:"category"`
	// Tags are the other tags the relay's write policy asks of a listing in the category, such as a location: each
	// a name, then its values. The canary sets its own tags beside them, as package monitor's Search says.
	Tags [][]string `json:"tags"`
}

// check checks a canary listing, which stands at path in the instance file.
func (l CanaryListing) check(c *checker, at string) {
	if l.Kind < firstAddressable || l.Kind > lastAddressable {
		c.refuse(at+".kind", NotAddressable)
	}
	c.required(at+".category", l.Category)
	for index, tag := range l.Tags {
		if c.isFull() {
			break
		}
		if len(tag) == 0 || tag[0] == "" {
			c.refuse(at+".tags"+item(index), BadTag)
		}
	}
}
