package budget

import (
	"slices"
	"strconv"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/nip11"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/ratelimit"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// Limits are a relay's budgets, as an operator's profile gives them. Each is off while it's zero, so a budget does
// nothing until the profile names it.
//
// A network is what one home gets: an IPv6 /64, or an IPv4 address. A site is a block of networks routed together:
// an IPv6 /48, which holds 65,536 networks and which one client can be routed whole, or an IPv4 address, which is its
// own site. Package ratelimit's Networks gives both. A budget per network alone lets a client spend it once for each
// network it holds, so the budgets per site bound what all of a site's networks spend together.
//
// A profile gives them as a JSON object, each by its name here with a lower-case first letter, and each Rate in its
// own form, which package strict reads and Check checks:
//
//	{
//	  "connectionsPerNetwork": 30, "connectionsPerSite": 120, "subscriptionsPerConnection": 20,
//	  "filtersPerRequest": 50, "valuesPerFilter": 64, "geohashCells": true, "maxLimit": 500,
//	  "readsPerNetwork": {"count": 60, "per": "20s"}, "readsPerSite": {"count": 240, "per": "20s"},
//	  "wraps": {"kinds": [1059], "perLogin": {"count": 30, "per": "1h"}},
//	  "reports": {"kinds": [1984], "perDevice": {"count": 5, "per": "1d"}},
//	  "newKeysPerNetwork": {"count": 20, "per": "1d"}, "newKeysPerSite": {"count": 80, "per": "1d"},
//	  "newKeysPerDevice": {"count": 3, "per": "30d"}
//	}
//
// A class of writes' Recipients are keys, which a profile never writes: whoever reads the profile sets them.
type Limits struct {
	// ConnectionsPerNetwork is the most connections one network holds open at once: an IPv6 /64, or an IPv4 address.
	ConnectionsPerNetwork int `json:"connectionsPerNetwork"`
	// ConnectionsPerSite is the most connections one site holds open at once, from all its networks together: an
	// IPv6 /48, or an IPv4 address.
	ConnectionsPerSite int `json:"connectionsPerSite"`
	// SubscriptionsPerConnection is the most subscriptions one connection holds open at once.
	SubscriptionsPerConnection int `json:"subscriptionsPerConnection"`
	// FiltersPerRequest is the most filters one read holds.
	FiltersPerRequest int `json:"filtersPerRequest"`
	// ValuesPerFilter is the most values one filter holds across all its lists: its IDs, its authors, its kinds and
	// every tag's values together, as NIP-11's max_filter_values publishes it (Limitation). A client that has more
	// splits a list over several filters, which match what the one would.
	ValuesPerFilter int `json:"valuesPerFilter"`
	// GeohashCells says each value a filter gives for #g is a geohash cell, as package geohash reads one: 1 to 12
	// characters of geohash's alphabet, in lower case, as NIP-52 and NIP-99 write a g tag. False leaves #g alone.
	GeohashCells bool `json:"geohashCells"`
	// MaxLimit is the most stored events one filter is served, and what one that asks for no limit is served
	// (ServedLimit). It isn't a refusal: NIP-11's max_limit says a relay clamps a filter's limit to it, and its
	// default_limit what a filter that asks for none is served, as Limitation publishes both; so the part that serves
	// the events, the relay behind the gate set to this number or a relay that serves them itself, serves at most this
	// many, whether a filter asks for more or for none.
	MaxLimit int `json:"maxLimit"`
	// ReadsPerNetwork is how often one network reads: REQs and COUNTs, from all its connections together.
	ReadsPerNetwork Rate `json:"readsPerNetwork"`
	// ReadsPerSite is how often one site reads, from all its networks together.
	ReadsPerSite Rate `json:"readsPerSite"`
	// Wraps paces gift wraps (NIP-59): their kinds, such as 1059, and how often each login and device writes them.
	Wraps WriteLimit `json:"wraps"`
	// Reports paces reports: their kinds, such as NIP-56's 1984, the keys a report is sent to in a gift wrap, such as
	// a relay's report key, and how often each login and device sends them.
	Reports WriteLimit `json:"reports"`
	// NewKeysPerNetwork is how often one network makes a key that has never logged in to the relay, from all its
	// connections together, such as twenty a day.
	NewKeysPerNetwork Rate `json:"newKeysPerNetwork"`
	// NewKeysPerSite is how often one site makes a key that has never logged in to the relay, from all its networks
	// together.
	NewKeysPerSite Rate `json:"newKeysPerSite"`
	// NewKeysPerDevice is how often one device makes a key that has never logged in to the relay, on every connection
	// it makes, such as three in thirty days.
	NewKeysPerDevice Rate `json:"newKeysPerDevice"`
}

// WriteLimit paces the writes of a class of events by who writes them, as the gate knows them, rather than by their
// author: by the keys a connection logged in as, and by the device its attestation names. An event is in the class
// when it's of one of Kinds, or when one of its p tags names one of Recipients, whatever its kind.
type WriteLimit struct {
	// Kinds are the kinds of the class's events, each one NIP-01 has: 0 to 65,535.
	Kinds []nostr.Kind `json:"kinds"`
	// Recipients are keys whose events are in the class whatever their kind, each as 64 lowercase hex digits: a
	// report gift-wrapped to a relay's report key is a report. A profile doesn't give them, since it never holds a key.
	Recipients []string `json:"-"`
	// PerLogin is how often each key writes them, on every connection that logged in as it: so a gift wrap, whose
	// author is a one-time key, is paced by the key its writer logged in as.
	PerLogin Rate `json:"perLogin"`
	// PerDevice is how often each device writes them, whichever keys its connections logged in as.
	PerDevice Rate `json:"perDevice"`
}

// Error is a refusal of this package's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

// ErrLimits is limits New refuses. The error that wraps it also wraps a strict.Errors, as Check gives it: each limit
// that's wrong, at its path as a profile names it, and what's wrong with it.
const ErrLimits Error = "budget: limits refused"

// What Check refuses limits with, each at the limit's path. Each says what the value must be, and never repeats it.
const (
	// BelowZero is a number, or a rate's count, below zero.
	BelowZero strict.Problem = "a number below zero: zero leaves a budget off"
	// NoTimeToRefill is a rate with a count above zero and no time, or less, to refill it over.
	NoTimeToRefill strict.Problem = "a count with no time to refill it over: give per"
	// PacesNothing is a rate for a class of writes that names neither kinds nor recipients, so it paces no event. A
	// profile names no recipients, so there its kinds are the way to name the class.
	PacesNothing strict.Problem = "a rate for a class with no kinds or recipients, which paces nothing: name its kinds"
)

// Check refuses, in c, each of the limits a budget can't keep, at its path under at as a profile names it, in the
// order Limits gives them: a number or a rate's count below zero; a rate with a count above zero and no time to refill
// it over, at its per; a class's kind NIP-01 doesn't have, at its place in the class's kinds, with nostr.OutOfRange,
// since no event is of it; and a rate for a class of writes with neither kinds nor recipients, at the class's kinds,
// since it would pace nothing. A rate with no count is off, whatever its per. New checks its limits with it at $, and a
// profile checks its budget section at the section's path, once strict has read it.
func (l Limits) Check(c *strict.Collector, at string) {
	numbers := []struct {
		name  string
		value int
	}{
		{"connectionsPerNetwork", l.ConnectionsPerNetwork},
		{"connectionsPerSite", l.ConnectionsPerSite},
		{"subscriptionsPerConnection", l.SubscriptionsPerConnection},
		{"filtersPerRequest", l.FiltersPerRequest},
		{"valuesPerFilter", l.ValuesPerFilter},
		{"maxLimit", l.MaxLimit},
	}
	for _, number := range numbers {
		if number.value < 0 {
			c.Refuse(at+"."+number.name, BelowZero)
		}
	}
	l.ReadsPerNetwork.check(c, at+".readsPerNetwork")
	l.ReadsPerSite.check(c, at+".readsPerSite")
	l.Wraps.check(c, at+".wraps")
	l.Reports.check(c, at+".reports")
	l.NewKeysPerNetwork.check(c, at+".newKeysPerNetwork")
	l.NewKeysPerSite.check(c, at+".newKeysPerSite")
	l.NewKeysPerDevice.check(c, at+".newKeysPerDevice")
}

// check refuses, in c, each of the limit's kinds NIP-01 doesn't have, at its place; its rate for no class of events, at
// its kinds; and each of its rates' faults.
func (w WriteLimit) check(c *strict.Collector, at string) {
	for index, kind := range w.Kinds {
		if kind < 0 || kind > largestKind {
			c.Refuse(at+".kinds["+strconv.Itoa(index)+"]", nostr.OutOfRange)
		}
	}
	if w.paces() && len(w.Kinds) == 0 && len(w.Recipients) == 0 {
		c.Refuse(at+".kinds", PacesNothing)
	}
	w.PerLogin.check(c, at+".perLogin")
	w.PerDevice.check(c, at+".perDevice")
}

// check refuses, in c, the rate's count below zero, at its count, or a count above zero with no time to refill it
// over, at its per.
func (r Rate) check(c *strict.Collector, at string) {
	switch {
	case r.Count < 0:
		c.Refuse(at+".count", BelowZero)
	case r.Count > 0 && r.Per <= 0:
		c.Refuse(at+".per", NoTimeToRefill)
	}
}

// largestKind is the largest kind there is: NIP-01's kinds run from 0 to 65,535, as package nostr reads them.
const largestKind nostr.Kind = 65535

// writeClass is one class of writes a budget paces: its limit, the class of its buckets and the refusal it gives.
type writeClass struct {
	limit   WriteLimit
	class   ratelimit.Class
	refusal Refusal
}

// writeClasses are the classes of writes the limits pace, in the order Write names the one that refuses: the
// narrower first, so a report gift-wrapped to a report key is refused as a report when both are spent.
func (l Limits) writeClasses() []writeClass {
	return []writeClass{
		{l.Reports, classReport, TooManyReports},
		{l.Wraps, classWrap, TooManyWraps},
	}
}

// pacedRate is one of the limits' rates, and the bucket it keeps when it's on.
type pacedRate struct {
	rate  Rate
	class ratelimit.Class
	scope ratelimit.Scope
}

// rates are every rate the limits give, on or off.
func (l Limits) rates() []pacedRate {
	rates := []pacedRate{
		{l.ReadsPerNetwork, classRead, ratelimit.ScopeNetwork64},
		{l.ReadsPerSite, classRead, ratelimit.ScopeNetwork48},
		{l.NewKeysPerNetwork, classNewKey, ratelimit.ScopeNetwork64},
		{l.NewKeysPerSite, classNewKey, ratelimit.ScopeNetwork48},
		{l.NewKeysPerDevice, classNewKey, scopeDevice},
	}
	for _, class := range l.writeClasses() {
		rates = append(rates,
			pacedRate{class.limit.PerLogin, class.class, ratelimit.ScopePublicKey},
			pacedRate{class.limit.PerDevice, class.class, scopeDevice})
	}
	return rates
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
// than Count. It's off while Count is zero, and Check refuses a Count below zero.
//
// A profile writes one as {"count": 60, "per": "20s"}, sixty at once and sixty again over each twenty seconds, which
// is three a second; per is a duration in package config's form: a whole number and s, m, h or d.
type Rate struct {
	// Count is how many at once, and how many each Per.
	Count int
	// Per is how long the budget takes to refill from empty.
	Per time.Duration
}

// UnmarshalJSON reads a rate in a profile's form, {"count": 60, "per": "20s"}, as package strict reads it, so a
// fault in it is refused at its path.
func (r *Rate) UnmarshalJSON(data []byte) error {
	var file struct {
		Count int             `json:"count"`
		Per   config.Duration `json:"per"`
	}
	if err := strict.Decode(data, &file); err != nil {
		return err
	}
	*r = Rate{Count: file.Count, Per: time.Duration(file.Per)}
	return nil
}

// The classes of the buckets a budget keeps, as package ratelimit names them.
const (
	// classRead paces a network's reads.
	classRead ratelimit.Class = "read"
	// classWrap paces gift wraps.
	classWrap ratelimit.Class = "wrap"
	// classReport paces reports.
	classReport ratelimit.Class = "report"
	// classNewKey paces new keys.
	classNewKey ratelimit.Class = "new-key"
)

// scopeDevice is the scope of a bucket kept for each device, by the value the gate knows it by.
const scopeDevice ratelimit.Scope = "device"

// on reports whether the rate is a budget: whether its Count is above zero. Check refuses one below.
func (r Rate) on() bool {
	return r.Count > 0
}

// limit is the bucket of class and scope that paces at the rate.
func (r Rate) limit(class ratelimit.Class, scope ratelimit.Scope) ratelimit.Limit {
	return ratelimit.Limit{Class: class, Scope: scope, Burst: r.Count, PerSecond: float64(r.Count) / r.Per.Seconds()}
}

// buckets are the buckets the limits' rates keep, one for each rate that's on.
func (l Limits) buckets() []ratelimit.Limit {
	var buckets []ratelimit.Limit
	for _, rate := range l.rates() {
		if rate.rate.on() {
			buckets = append(buckets, rate.rate.limit(rate.class, rate.scope))
		}
	}
	return buckets
}

// paces reports whether the limit paces anything: whether one of its rates is on.
func (w WriteLimit) paces() bool {
	return w.PerLogin.on() || w.PerDevice.on()
}

// holds reports whether event is in the limit's class: of one of its kinds, or to one of its recipients.
func (w WriteLimit) holds(event nostr.Event) bool {
	return slices.Contains(w.Kinds, event.Kind) ||
		len(w.Recipients) > 0 && slices.ContainsFunc(event.TagValues("p"), func(recipient string) bool {
			return slices.Contains(w.Recipients, recipient)
		})
}

// Limitation is what the limits publish in a relay's information document (NIP-11), so a client keeps to them: the
// numbers a budget of them enforces, each under the name a client reads it by, and nothing it doesn't. Each that's
// off is left out. What a filter is served is published as ServedLimit gives it: MaxLimit as max_limit, and what a
// filter that asks for no limit is served as default_limit, so a client counts what each filter gets. The budget's
// other limits have no field a client reads; a relay's other limits, such as an event's age and size, and the pace of
// every write, are its write policy's to publish.
func (l Limits) Limitation() nip11.Limitation {
	limitation := nip11.Limitation{
		MaxSubscriptions: l.SubscriptionsPerConnection,
		MaxLimit:         l.MaxLimit,
		MaxFilters:       l.FiltersPerRequest,
		MaxFilterValues:  l.ValuesPerFilter,
	}
	if served, bounded := l.ServedLimit(nostr.Filter{}); bounded {
		limitation.DefaultLimit = int(served)
	}
	return limitation
}
