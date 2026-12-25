package budget

import (
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// Refusal is why the budget refuses what a connection asks: the rule that refused, by the id a client reads in a
// refusal's brackets (package nostr's Reason), so that it words the refusal in its user's language.
type Refusal string

// The budget's refusals of connections.
const (
	// TooManyConnections is a connection from a network that holds Limits.ConnectionsPerNetwork open already, or
	// from a site that holds ConnectionsPerSite.
	TooManyConnections Refusal = "budget.connections"
)

// The budget's refusals of reads.
const (
	// TooManyFilters is a read of more filters than Limits.FiltersPerRequest.
	TooManyFilters Refusal = "budget.filters"
	// TooManyValues is a filter of more values than Limits.ValuesPerFilter, in all its lists together.
	TooManyValues Refusal = "budget.values"
	// NotACell is a filter with a #g value that isn't a geohash cell, under Limits.GeohashCells.
	NotACell Refusal = "budget.cell"
	// TooManySubscriptions is a read that would open one more subscription than Limits.SubscriptionsPerConnection.
	TooManySubscriptions Refusal = "budget.subscriptions"
	// ReadsTooFast is a read from a network that has spent its Limits.ReadsPerNetwork, or a site its ReadsPerSite.
	ReadsTooFast Refusal = "budget.reads"
)

// The budget's refusals of writes.
const (
	// TooManyWraps is a gift wrap from a login or a device that has spent its Limits.Wraps.
	TooManyWraps Refusal = "budget.wraps"
	// TooManyReports is a report from a login or a device that has spent its Limits.Reports.
	TooManyReports Refusal = "budget.reports"
)

// The budget's refusals of logins.
const (
	// TooManyNewKeys is a login as a new key from a network, a site or a device that has spent its
	// Limits.NewKeysPerNetwork, NewKeysPerSite or NewKeysPerDevice.
	TooManyNewKeys Refusal = "budget.new-keys"
)

// Decision is what the budget decides of one ask.
type Decision struct {
	// Refusal is why the ask is refused; "" when it may go on.
	Refusal Refusal
	// Retry is how long until the budget can pay for the ask, for a refusal a wait lifts; 0 for any other.
	Retry time.Duration
}

// Words are the words of the budget's refusals, by the refusal they word, as an operator's profile gives them: words
// a person reads, never what a connection sent. A refusal they don't word has the package's own, neutral words.
type Words map[Refusal]string

// Reason is the decision d as a relay sends it: the refusal's code, its words in w or else the package's, the refusal
// as its rule, which a client maps to words of its own, and for a pace, the wait as its retry hint. A refusal no wait
// lifts is restricted, and a pace is rate-limited (NIP-01). A refusal the package doesn't give is restricted, with no
// rule; a decision that refuses nothing has no reason.
func (w Words) Reason(d Decision) nostr.Reason {
	if d.Refusal == "" {
		return nostr.Reason{}
	}
	code, words, known := d.Refusal.wording()
	if !known {
		return nostr.Reason{Code: nostr.CodeRestricted, Words: "refused"}
	}
	if given, found := w[d.Refusal]; found {
		words = given
	}
	reason := nostr.Reason{Code: code, Words: words, Rule: string(d.Refusal)}
	if code == nostr.CodeRateLimited {
		reason.Retry = d.Retry
	}
	return reason
}

// UnknownRefusal is an id that names no refusal the budget gives, as Refusal's UnmarshalText reads one.
const UnknownRefusal strict.Problem = "a refusal the budget doesn't give"

// UnmarshalText reads a refusal the budget gives, by its id, as a profile's words name it, and refuses any other with
// UnknownRefusal.
func (r *Refusal) UnmarshalText(text []byte) error {
	if _, _, known := Refusal(text).wording(); !known {
		return UnknownRefusal
	}
	*r = Refusal(text)
	return nil
}

// wording is the code of r and the package's own words for it; false for a refusal the package doesn't give.
func (r Refusal) wording() (nostr.Code, string, bool) {
	switch r {
	case TooManyConnections:
		return nostr.CodeRestricted, "too many connections from this network", true
	case TooManyFilters:
		return nostr.CodeRestricted, "too many filters in one request", true
	case TooManyValues:
		return nostr.CodeRestricted, "too many values in one filter", true
	case NotACell:
		return nostr.CodeRestricted, "a #g value that isn't a geohash cell", true
	case TooManySubscriptions:
		return nostr.CodeRestricted, "too many subscriptions open on this connection", true
	case ReadsTooFast:
		return nostr.CodeRateLimited, "reading too fast from this network", true
	case TooManyWraps:
		return nostr.CodeRateLimited, "sending gift wraps too fast", true
	case TooManyReports:
		return nostr.CodeRateLimited, "sending reports too fast", true
	case TooManyNewKeys:
		return nostr.CodeRateLimited, "too many new keys", true
	}
	return "", "", false
}
