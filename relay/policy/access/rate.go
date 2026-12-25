package access

import (
	"math"
	"slices"
	"strconv"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
	"github.com/noidme-git/NamusKit/relay/ratelimit"
)

// RateOptions are the rate rule's options, as a profile gives them:
//
//	{"network": {"burst": 60, "perSecond": 3}}
//
// lets the clients on one network write 60 events at once, then 3 a second, and
//
//	{"network": {"burst": 60, "perSecond": 3}, "key": {"burst": 20, "perSecond": 0.2}}
//
// also lets one author's key, from any network, write 20 events at once, then one each five seconds. The kinds and
// sources a rule gives apply to both its buckets: with "kinds": [30402], each network's bucket would pace only
// listings too.
type RateOptions struct {
	// ID names the rule in its chain; "rate" when it's empty.
	ID string `json:"id"`
	// Network is the bucket each network has: every client on one IPv6 /64, or at one IPv4 address, shares it, as
	// the relay names the network by a keyed hash (policy.Source). Events that came by no client's network, from an
	// import, a stream or a sync, share one, when the rule paces their source.
	Network *Bucket `json:"network"`
	// Key is the bucket each author's key has, from any network. A gift wrap's author is a key made for it, so a
	// key's bucket paces gift wraps no more than the network's does.
	Key *Bucket `json:"key"`
	// Kinds are the kinds it paces; every kind when they're left out.
	Kinds []nostr.Kind `json:"kinds"`
	// Sources are the sources it paces: ["IP4", "IP6"], every client's, when it's left out.
	Sources []policy.SourceType `json:"sources"`
	// Words are the refusal's words: "too many events, try again later" when it's empty.
	Words string `json:"words"`
}

// Bucket is how fast one sender may write: a token bucket that holds Burst events at once and gains PerSecond more
// each second, never more than Burst. A rate rule's buckets are the numbers a relay publishes as its write buckets,
// for each network and each key (NIP-11's limitation, write_buckets), so a client paces itself before the relay
// refuses it.
type Bucket struct {
	// Burst is how many events may go at once, when the bucket is full: at least 1.
	Burst int `json:"burst"`
	// PerSecond is how many events the bucket gains each second: above zero, and a fraction, such as 0.2, for fewer
	// than one.
	PerSecond float64 `json:"perSecond"`
}

// defaultRateWords are a rate refusal's words when its options give none.
const defaultRateWords = "too many events, try again later"

// defaultSources are the sources a rate rule paces when its options leave them out: the clients connected over IPv4
// and IPv6.
func defaultSources() []policy.SourceType {
	return []policy.SourceType{policy.SourceIPv4, policy.SourceIPv6}
}

// writes is the class of the rate's buckets in its table.
const writes ratelimit.Class = "write"

// longestRetry is the longest wait a reason gives as its retry, 2^31 − 1 seconds.
const longestRetry = (1<<31 - 1) * time.Second

// rate is the rule that paces the events of its kinds from its sources by token buckets, one for each network and one
// for each key: an event passes only when every one of its buckets holds a token, and spends one from each. It spends
// only when its chain reaches it, so an event an earlier rule refused spends nothing, and only when the event passes,
// so a refusal lends no bucket anything. It refuses one that would wait as rate-limited, with the rule "<id>." and the
// bucket whose wait is the longer, "network" or "key", and the wait as its retry.
//
// Its table's clock is the time of the event it decides (Input.Now), so it reads no clock of its own, and its buckets
// start full when its profile is built.
type rate struct {
	id      string
	paced   []paced
	kinds   []nostr.Kind
	sources []policy.SourceType
	words   string
	table   *ratelimit.Table
	now     time.Time // the time of the event the rule decides, which its table reads
}

// paced is one of a rate's buckets: the bucket's name in a refusal's rule, the scope its keys are in, and how fast it
// fills.
type paced struct {
	name      string
	scope     ratelimit.Scope
	perSecond float64
}

// newRate makes a rate rule from its options, refusing at its path each that is wrong.
func newRate(o *profile.Options) policy.Rule {
	options := RateOptions{Sources: defaultSources()}
	if !o.Decode(&options) {
		return nil
	}
	r := &rate{id: or(options.ID, "rate"), kinds: slices.Clone(options.Kinds), sources: slices.Clone(options.Sources),
		words: or(options.Words, defaultRateWords)}
	var limits []ratelimit.Limit
	for _, each := range []struct {
		bucket *Bucket
		paced  paced
	}{
		{options.Network, paced{name: "network", scope: ratelimit.ScopeNetwork64}},
		{options.Key, paced{name: "key", scope: ratelimit.ScopePublicKey}},
	} {
		if each.bucket == nil {
			continue
		}
		if each.bucket.Burst < 1 {
			o.Refuse("$."+each.paced.name+".burst", BadBurst)
		}
		if !(each.bucket.PerSecond > 0) {
			o.Refuse("$."+each.paced.name+".perSecond", BadRate)
		}
		each.paced.perSecond = each.bucket.PerSecond
		r.paced = append(r.paced, each.paced)
		limits = append(limits, ratelimit.Limit{Class: writes, Scope: each.paced.scope, Burst: each.bucket.Burst,
			PerSecond: each.bucket.PerSecond})
	}
	if len(r.paced) == 0 {
		o.Refuse("$", NoBuckets)
	}
	if options.Kinds != nil {
		checkKinds(o, "$.kinds", options.Kinds)
	}
	if len(options.Sources) == 0 {
		o.Refuse("$.sources", NoSources)
	}
	for index, source := range options.Sources {
		if !isSource(source) {
			o.Refuse("$.sources["+strconv.Itoa(index)+"]", BadSource)
		}
	}
	if options.Words != "" {
		o.Words("$.words", options.Words)
	}
	table, err := ratelimit.NewTable(ratelimit.Config{Limits: limits}, r.clock)
	if err != nil {
		return nil // options it refuses; those refused above, the profile reports
	}
	r.table = table
	return r
}

// isSource reports whether source is one the relay's plugin protocol names.
func isSource(source policy.SourceType) bool {
	return slices.Contains([]policy.SourceType{policy.SourceIPv4, policy.SourceIPv6, policy.SourceImport,
		policy.SourceStream, policy.SourceSync}, source)
}

// clock is the rule's table's clock: the time of the event it decides.
func (r *rate) clock() time.Time {
	return r.now
}

// ID names the rule in its chain.
func (r *rate) ID() string {
	return r.id
}

// Check takes a token from each of an event's buckets, when it's of a kind and from a source the rule paces, and
// refuses it when they don't all hold one. It has no opinion on any other event, nor on one that passes.
func (r *rate) Check(in policy.Input, _ policy.Facts) (policy.Verdict, bool) {
	if !slices.Contains(r.sources, in.Source.Type) || len(r.kinds) > 0 && !slices.Contains(r.kinds, in.Event.Kind) {
		return policy.Verdict{}, false
	}
	keys := make([]ratelimit.Key, len(r.paced))
	for index, bucket := range r.paced {
		id := in.Source.Network
		if bucket.scope == ratelimit.ScopePublicKey {
			id = in.Event.PubKey
		}
		keys[index] = ratelimit.Key{Class: writes, Scope: bucket.scope, ID: id}
	}
	r.now = in.Now
	wait, passes := r.table.Take(1, keys...)
	if passes {
		return policy.Verdict{}, false
	}
	return policy.Verdict{Action: policy.Reject, Reason: nostr.Reason{Code: nostr.CodeRateLimited, Words: r.words,
		Rule: r.id + "." + r.lacking(keys).name, Retry: min(wait, longestRetry)}}, true
}

// lacking is the bucket that waits the longest for a token at the rule's now, of those keys name, after the table
// refused a take from them; of buckets that wait as long, the first.
func (r *rate) lacking(keys []ratelimit.Key) paced {
	longest, at := math.Inf(-1), 0
	for index, bucket := range r.paced {
		if wait := (1 - r.table.Level(keys[index])) / bucket.perSecond; wait > longest {
			longest, at = wait, index
		}
	}
	return r.paced[at]
}
