package monitor

import (
	"context"
	"slices"
	"strconv"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

// SearchPoll is how long a search canary waits between its searches for the listing it just listed, which the
// search relay indexes as it follows the relay.
const SearchPoll = 2 * time.Second

// listingAddress is the d tag of a search canary's listings: one address for every run's listing, so each replaces
// the one before.
const listingAddress = "canary"

// Listing is what a search canary lists, so the search relay has a listing of the monitor's own to find.
type Listing struct {
	// Kind is the listing's kind: an addressable kind the search relay indexes, such as NIP-99's 30402.
	Kind nostr.Kind
	// Category is the reserved category the listing goes in, as its t tag: one the app never shows people, so no
	// one but the monitor sees its listings.
	Category string
	// Tags are more tags each listing carries, such as a location: those the relay's write policy asks of a listing
	// in the category. The canary sets its own d, t, title and expiration tags, so Tags names none of them.
	Tags [][]string
}

// canaryTags are the tags a search canary sets on its listings itself.
func canaryTags() []string {
	return []string{"d", "t", "title", "expiration"}
}

// namesCanaryTag reports whether tags name a tag the search canary sets itself.
func namesCanaryTag(tags [][]string) bool {
	return slices.ContainsFunc(tags, func(tag []string) bool {
		return len(tag) > 0 && slices.Contains(canaryTags(), tag[0])
	})
}

// Search is a canary of a search relay: it lists a listing in the reserved category on relay, as the monitor's key,
// with the d tag "canary", so each run's listing replaces the one before; with a title of one word made from the
// time, which tells this run's listing from the ones before; and expiring after relay's Lifetime (NIP-40). Then it
// searches the search relay at search for that word among the monitor's listings in the category (NIP-50), every
// SearchPoll on search's clock, until the search finds the listing as it was signed, which passes it, or the
// monitor's time limit ends the check. It logs in to either relay when it asks. It returns ErrOptions for no name, a
// kind that isn't addressable, no category, a tag with no name or one the canary sets itself, or a Relay Accepted
// doesn't take.
func Search(name string, relay, search Relay, listing Listing) (Canary, error) {
	if checkSocket(name, relay, listing.Kind) != nil || checkSocket(name, search, listing.Kind) != nil ||
		listing.Kind.Class() != nostr.Addressable || listing.Category == "" || namesCanaryTag(listing.Tags) ||
		slices.ContainsFunc(listing.Tags, func(tag []string) bool { return len(tag) == 0 || tag[0] == "" }) {
		return Canary{}, ErrOptions
	}
	extra := cloneTags(listing.Tags)
	return Canary{Name: name, Check: func(ctx context.Context) error {
		now := relay.clock().Now()
		word := wordOf(now)
		tags := append([][]string{{"d", listingAddress}, {"t", listing.Category}, {"title", "canary " + word},
			{"expiration", strconv.FormatInt(now.Add(relay.lifetime()).Unix(), 10)}}, cloneTags(extra)...)
		event, err := relay.Signer.Sign(ctx, nostr.Event{Kind: listing.Kind, CreatedAt: now.Unix(), Tags: tags})
		if err != nil {
			return failed("the monitor's key signed no canary listing", err)
		}
		if err := publish(ctx, relay, event, "the relay refused the canary listing"); err != nil {
			return err
		}
		reader, err := open(ctx, search)
		if err != nil {
			return failed("the search relay took no connection", err)
		}
		defer reader.close()
		filter := nostr.Filter{Kinds: []nostr.Kind{listing.Kind}, Authors: []string{event.PubKey},
			Tags: map[string][]string{"t": {listing.Category}}, Search: &word}
		for {
			found, err := reader.query(ctx, filter)
			if err != nil {
				return err
			}
			if holds(found, event) {
				return nil
			}
			select {
			case <-ctx.Done():
				return failed("the search relay didn't find the canary listing", ctx.Err())
			case <-search.clock().After(SearchPoll):
			}
		}
	}}, nil
}

// wordOf is a word of lowercase letters made from a time in whole seconds, the time written in base 26.
func wordOf(at time.Time) string {
	seconds := max(at.Unix(), 0)
	letters := []byte{byte('a' + seconds%26)}
	for seconds /= 26; seconds > 0; seconds /= 26 {
		letters = append(letters, byte('a'+seconds%26))
	}
	slices.Reverse(letters)
	return string(letters)
}

// cloneTags is a copy of tags that shares no list with them.
func cloneTags(tags [][]string) [][]string {
	cloned := make([][]string, len(tags))
	for index, tag := range tags {
		cloned[index] = slices.Clone(tag)
	}
	return cloned
}
