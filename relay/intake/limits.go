package intake

import (
	"errors"
	"fmt"
	"io"
	"time"

	"github.com/noidme-git/NamusKit/relay/ratelimit"
)

// Pace is how many reports a limit takes from one source: Burst at once, and then one more each Every, never more
// than Burst in hand. The zero Pace is no limit.
type Pace struct {
	// Burst is how many reports it takes at once.
	Burst int
	// Every is how long it takes to earn one more.
	Every time.Duration
}

// Limits are how many reports an intake takes from one source (SR6 step 3), each a Pace: from the key that made them
// (Report.From), and from the device and the network the caller's Origin names, when it knows them. A report past a
// limit is Refused with RateLimited, and Result.RetryAfter says when the limits take another. The limits count
// reports that name a reason the catalogue gives, for their kind of subject; drafts, which the relay's own services
// write, aren't limited.
type Limits struct {
	// PerKey is the pace for one key, which every report has: required.
	PerKey Pace
	// PerDevice is the pace for one device; the zero Pace for none.
	PerDevice Pace
	// PerNetwork is the pace for one home network, an IPv6 /64 or an IPv4 address, as package ratelimit counts
	// networks: a household shares one. The zero Pace for none.
	PerNetwork Pace
}

// DefaultLimits are the kits' own pace: 20 reports from one key at once, and then one more every 3 minutes, as a
// person's device files no more than 20 in an hour; and none by device or by network, which only an operator can
// judge.
func DefaultLimits() Limits {
	return Limits{PerKey: Pace{Burst: 20, Every: 3 * time.Minute}}
}

// The class and the scope of their own that the limits' buckets are kept under, in package ratelimit's table.
const (
	limitClass  ratelimit.Class = "report"
	scopeDevice ratelimit.Scope = "device"
)

// limiter keeps the limits' buckets, under keys that hold no key, device or address in clear (ratelimit.Keyer).
type limiter struct {
	limits Limits
	table  *ratelimit.Table
	keyer  ratelimit.Keyer
}

// newLimiter makes the limiter for limits, on the clock now, its keys under a salt read from random. It refuses
// limits without a pace per key, or with a pace that isn't the zero Pace and hasn't a burst of 1 or more and a time
// above zero, and randomness that runs out before a salt.
func newLimiter(limits Limits, random io.Reader, now func() time.Time) (*limiter, error) {
	var config ratelimit.Config
	for _, limit := range []struct {
		name  string
		pace  Pace
		scope ratelimit.Scope
	}{
		{"per key", limits.PerKey, ratelimit.ScopePublicKey},
		{"per device", limits.PerDevice, scopeDevice},
		{"per network", limits.PerNetwork, ratelimit.ScopeNetwork64},
	} {
		switch {
		case limit.pace == (Pace{}) && limit.scope == ratelimit.ScopePublicKey:
			return nil, errors.New("no limit per key")
		case limit.pace == (Pace{}):
			continue
		case limit.pace.Burst < 1 || limit.pace.Every <= 0:
			return nil, fmt.Errorf("a limit %s without a burst of 1 or more and a time above zero", limit.name)
		}
		config.Limits = append(config.Limits, ratelimit.Limit{Class: limitClass, Scope: limit.scope,
			Burst: limit.pace.Burst, PerSecond: float64(time.Second) / float64(limit.pace.Every)})
	}
	table, err := ratelimit.NewTable(config, now)
	if err != nil {
		return nil, err
	}
	keyer, err := ratelimit.NewKeyer(random)
	if err != nil {
		return nil, err
	}
	return &limiter{limits: limits, table: table, keyer: keyer}, nil
}

// take spends a report from every limit a report from key, which came from origin, meets: it reports whether they
// took it, and when they didn't, how long until they take another.
func (l *limiter) take(key string, origin Origin) (time.Duration, bool) {
	keys := []ratelimit.Key{l.keyer.Key(limitClass, ratelimit.ScopePublicKey, key)}
	if l.limits.PerDevice != (Pace{}) && origin.Device != "" {
		keys = append(keys, l.keyer.Key(limitClass, scopeDevice, origin.Device))
	}
	if home, _ := ratelimit.Networks(origin.Network); l.limits.PerNetwork != (Pace{}) && home.IsValid() {
		keys = append(keys, l.keyer.Key(limitClass, ratelimit.ScopeNetwork64, home.String()))
	}
	return l.table.Take(1, keys...)
}
