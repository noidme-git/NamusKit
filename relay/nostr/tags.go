package nostr

import "iter"

// TagValues is the first value of each of the event's tags named name, in the event's order: the value relays index
// and filters match (NIP-01). A tag with only its name gives none, and names are case-sensitive. Every reader of
// tags in this package reads them as TagValues does.
func (e Event) TagValues(name string) []string {
	var values []string
	for tag := range e.tagsNamed(name) {
		values = append(values, tag[1])
	}
	return values
}

// Expiration is the date the event's expiration tag gives (NIP-40), in seconds since 1970 began, and whether it gives
// one: after that date a relay drops the event and doesn't serve it. It returns BadExpiration when the event gives
// more than one, or one that isn't a date from 0 to 2^53 − 1 written in decimal with no sign and no leading zero. A
// tag with only its name gives none, as TagValues reads tags.
func (e Event) Expiration() (int64, bool, error) {
	values := e.TagValues("expiration")
	switch {
	case len(values) == 0:
		return 0, false, nil
	case len(values) > 1:
		return 0, false, BadExpiration
	}
	date, isDate := parseDecimal(values[0], largestExactInteger)
	if !isDate {
		return 0, false, BadExpiration
	}
	return date, true, nil
}

// tagsNamed yields the event's tags named name that have a value, whole, in the event's order: the one place that
// reads a tag's name, which TagValues and every other reader of tags here go through.
func (e Event) tagsNamed(name string) iter.Seq[[]string] {
	return func(yield func([]string) bool) {
		for _, tag := range e.Tags {
			if len(tag) > 1 && tag[0] == name && !yield(tag) {
				return
			}
		}
	}
}
