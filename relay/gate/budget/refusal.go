package budget

import (
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

// Refusal is why the budget refuses what a connection asks: the rule that refused, by the id a client reads in a
// refusal's brackets (package nostr's Reason), so that it words the refusal in its user's language.
type Refusal string

// The budget's refusals of connections.
const (
	// TooManyConnections is a connection from a network that holds ConnectionsPerNetwork open already.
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
	// ReadsTooFast is a read from a network that has spent its Limits.ReadsPerNetwork.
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
	// TooManyNewKeys is a login as a new key from a network or a device that has spent its Limits.NewKeysPerNetwork
	// or NewKeysPerDevice.
	TooManyNewKeys Refusal = "budget.new-keys"
)

// Decision is what the budget decides of one ask.
type Decision struct {
	// Refusal is why the ask is refused; "" when it may go on.
	Refusal Refusal
	// Retry is how long until the budget can pay for the ask, for a refusal a wait lifts; 0 for any other.
	Retry time.Duration
}

// Reason is the decision as a relay sends it: the refusal's code and words, the refusal as its rule, and for a pace,
// the wait as its retry hint. A refusal no wait lifts is restricted, and a pace is rate-limited (NIP-01). A refusal
// the package doesn't give is restricted, with no rule; a decision that refuses nothing has no reason.
func (d Decision) Reason() nostr.Reason {
	if d.Refusal == "" {
		return nostr.Reason{}
	}
	code, words, known := d.Refusal.wording()
	if !known {
		return nostr.Reason{Code: nostr.CodeRestricted, Words: "refused"}
	}
	reason := nostr.Reason{Code: code, Words: words, Rule: string(d.Refusal)}
	if code == nostr.CodeRateLimited {
		reason.Retry = d.Retry
	}
	return reason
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
