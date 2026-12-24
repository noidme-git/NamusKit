package budget

import (
	"fmt"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/ratelimit"
)

// Limits are a relay's budgets, as an operator's profile gives them. Each is off while it's zero, so a budget does
// nothing until the profile names it.
type Limits struct {
	// ConnectionsPerNetwork is the most connections one network holds open at once: an IPv6 /64, or an IPv4 address.
	ConnectionsPerNetwork int
	// SubscriptionsPerConnection is the most subscriptions one connection holds open at once.
	SubscriptionsPerConnection int
	// FiltersPerRequest is the most filters one read holds.
	FiltersPerRequest int
	// ValuesPerFilter is the most values each list of a filter holds: its IDs, its authors, its kinds and each tag's
	// values. A client that has more splits the list over several filters, which match what the one would.
	ValuesPerFilter int
	// GeohashCells says each value a filter gives for #g is a geohash cell, as package geohash reads one: 1 to 12
	// characters of geohash's alphabet, in lower case, as NIP-52 and NIP-99 write a g tag. False leaves #g alone.
	GeohashCells bool
	// MaxLimit is the most stored events one filter is served (ServedLimit). It isn't a refusal: NIP-11's max_limit
	// says a relay clamps a filter's limit to it, so the part that serves the events, the relay behind the gate set to
	// this number or a relay that serves them itself, serves at most this many.
	MaxLimit int
	// ReadsPerNetwork is how often one network reads: REQs and COUNTs, from all its connections together.
	ReadsPerNetwork Rate
	// Wraps paces gift wraps (NIP-59): their kinds, such as 1059, and how often each writes them.
	Wraps WriteLimit
}

// WriteLimit paces the writes of some kinds by who writes them, as the gate knows them, rather than by their author.
type WriteLimit struct {
	// Kinds are the kinds of the events it paces. A rate that's on needs them.
	Kinds []nostr.Kind
	// PerLogin is how often each key writes them, on every connection that logged in as it: so a gift wrap, whose
	// author is a one-time key, is paced by the key its writer logged in as.
	PerLogin Rate
}

// Error is a refusal of this package's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

// ErrLimits is limits New refuses. The error it wraps names the limit and what's wrong with it.
const ErrLimits Error = "budget: limits refused"

// check refuses limits a budget can't keep, naming the first it finds: a number below zero, and a rate with a count
// below zero, or above zero with no time to refill it over. A rate with no count is off, whatever its Per.
func (l Limits) check() error {
	numbers := []struct {
		name  string
		value int
	}{
		{"ConnectionsPerNetwork", l.ConnectionsPerNetwork},
		{"SubscriptionsPerConnection", l.SubscriptionsPerConnection},
		{"FiltersPerRequest", l.FiltersPerRequest},
		{"ValuesPerFilter", l.ValuesPerFilter},
		{"MaxLimit", l.MaxLimit},
	}
	for _, number := range numbers {
		if number.value < 0 {
			return fmt.Errorf("%w: %s: a number below zero", ErrLimits, number.name)
		}
	}
	rates := []struct {
		name string
		rate Rate
	}{
		{"ReadsPerNetwork", l.ReadsPerNetwork},
		{"Wraps.PerLogin", l.Wraps.PerLogin},
	}
	for _, rate := range rates {
		switch {
		case rate.rate.Count < 0:
			return fmt.Errorf("%w: %s: a count below zero", ErrLimits, rate.name)
		case rate.rate.Count > 0 && rate.rate.Per <= 0:
			return fmt.Errorf("%w: %s: a count with no time to refill it over", ErrLimits, rate.name)
		}
	}
	if l.Wraps.paces() && len(l.Wraps.Kinds) == 0 {
		return fmt.Errorf("%w: Wraps.Kinds: none, for a rate that's on", ErrLimits)
	}
	return nil
}

// ServedLimit is the most stored events filter is served: its own limit, but MaxLimit when it asks for more or leaves
// its limit out. False when neither bounds it: with no MaxLimit, a filter that leaves its limit out.
func (l Limits) ServedLimit(filter nostr.Filter) (limit int64, bounded bool) {
	switch {
	case l.MaxLimit == 0 && filter.Limit == nil:
		return 0, false
	case l.MaxLimit == 0:
		return *filter.Limit, true
	case filter.Limit == nil:
		return int64(l.MaxLimit), true
	}
	return min(*filter.Limit, int64(l.MaxLimit)), true
}

// Rate is a budget that refills: Count at once, and Count again over each Per, a little at a time, never holding more
// than Count. It's off while Count is zero.
type Rate struct {
	// Count is how many at once, and how many each Per.
	Count int
	// Per is how long the budget takes to refill from empty.
	Per time.Duration
}

// The classes of the buckets a budget keeps, as package ratelimit names them.
const (
	// classRead paces a network's reads.
	classRead ratelimit.Class = "read"
	// classWrap paces gift wraps.
	classWrap ratelimit.Class = "wrap"
)

// on reports whether the rate is a budget: whether its Count isn't zero.
func (r Rate) on() bool {
	return r.Count != 0
}

// limit is the bucket of class and scope that paces at the rate.
func (r Rate) limit(class ratelimit.Class, scope ratelimit.Scope) ratelimit.Limit {
	return ratelimit.Limit{Class: class, Scope: scope, Burst: r.Count, PerSecond: float64(r.Count) / r.Per.Seconds()}
}

// buckets are the buckets the limits' rates keep, one for each rate that's on.
func (l Limits) buckets() []ratelimit.Limit {
	var buckets []ratelimit.Limit
	if l.ReadsPerNetwork.on() {
		buckets = append(buckets, l.ReadsPerNetwork.limit(classRead, ratelimit.ScopeNetwork64))
	}
	if l.Wraps.PerLogin.on() {
		buckets = append(buckets, l.Wraps.PerLogin.limit(classWrap, ratelimit.ScopePublicKey))
	}
	return buckets
}

// paces reports whether the limit paces anything: whether one of its rates is on.
func (w WriteLimit) paces() bool {
	return w.PerLogin.on()
}
