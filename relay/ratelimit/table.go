// Package ratelimit paces work by token buckets. A bucket holds a burst of tokens at once and gains more at a steady
// rate a second, never more than the burst. A Table keeps a bucket for each key it meets, by the limit its config
// gives the key's class and scope; a take that names several keys passes only when every one of their buckets can
// pay, so the strictest bucket decides, and a refusal says how long until all of them can: the retry hint.
//
// Level: molecule.
package ratelimit

import (
	"fmt"
	"math"
	"slices"
	"sync"
	"time"
)

// Class names what a bucket paces, such as writes, logins or uploads. The caller names its own classes.
type Class string

// Scope says what a key's ID stands for, so one class can keep a bucket for each: a network, a public key, or
// everyone at once. A caller may name scopes of its own beside these.
type Scope string

const (
	// ScopeNetwork64 is a home network: an IPv6 /64, or an IPv4 address.
	ScopeNetwork64 Scope = "net64"
	// ScopeNetwork48 is a site's networks: an IPv6 /48, or an IPv4 address.
	ScopeNetwork48 Scope = "net48"
	// ScopePublicKey is one public key, such as an event's author.
	ScopePublicKey Scope = "key"
	// ScopeEveryone is one bucket every taker shares. Its keys leave the ID empty.
	ScopeEveryone Scope = "all"
)

// Key names one bucket: the class it paces, the scope of its ID, and the ID.
type Key struct {
	Class Class
	Scope Scope
	ID    string
}

// Limit is the bucket each key of one class and scope gets: Burst tokens at once, then PerSecond more each second,
// never more than Burst.
type Limit struct {
	Class     Class
	Scope     Scope
	Burst     int
	PerSecond float64
}

// Config is a table's limits, one for each class and scope it paces.
type Config struct {
	Limits []Limit
}

// Never is the wait Take gives for what no wait lets through.
const Never = time.Duration(math.MaxInt64)

// Error is a refusal of this package's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

// ErrConfig is a config NewTable refuses. The error it wraps names the limit and what's wrong with it.
const ErrConfig Error = "ratelimit: config refused"

// kind is the class and scope a limit is for.
type kind struct {
	class Class
	scope Scope
}

// bucket is one key's tokens, as they were at a time.
type bucket struct {
	tokens float64
	at     time.Time
}

// Table keeps a bucket for each key it meets. Several goroutines may use it at once.
type Table struct {
	now     func() time.Time
	limits  map[kind]Limit
	lock    sync.Mutex
	buckets map[Key]*bucket
}

// NewTable makes a table that paces by the config's limits on the clock now. It refuses a limit without a class or
// a scope, with a burst below 1 or a rate a second that isn't a number above zero, and a class and scope given twice.
func NewTable(config Config, now func() time.Time) (*Table, error) {
	limits := make(map[kind]Limit, len(config.Limits))
	for index, limit := range config.Limits {
		problem := ""
		switch {
		case limit.Class == "" || limit.Scope == "":
			problem = "no class or scope"
		case limit.Burst < 1:
			problem = "a burst below 1"
		case !(limit.PerSecond > 0) || math.IsInf(limit.PerSecond, 1):
			problem = "a rate a second that isn't a number above zero"
		}
		if _, given := limits[kind{limit.Class, limit.Scope}]; given && problem == "" {
			problem = "a class and scope given before"
		}
		if problem != "" {
			return nil, fmt.Errorf("%w: limit %d (%q, %q): %s", ErrConfig, index, limit.Class, limit.Scope, problem)
		}
		limits[kind{limit.Class, limit.Scope}] = limit
	}
	return &Table{now: now, limits: limits, buckets: map[Key]*bucket{}}, nil
}

// Take spends cost tokens from the bucket of every key it's given, and passes when each of them holds that many
// now. When one doesn't, it spends nothing and refuses, with the wait until every bucket holds the cost: the
// strictest bucket decides. A key given twice pays once. A key's first take finds its bucket full.
//
// It refuses with the wait Never a cost below 1, a cost over a bucket's burst, a take with no keys, and a key whose
// class and scope have no limit, so a misspelt class is never left unpaced.
func (t *Table) Take(cost int, keys ...Key) (wait time.Duration, ok bool) {
	if cost < 1 || len(keys) == 0 {
		return Never, false
	}
	now := t.now()
	t.lock.Lock()
	defer t.lock.Unlock()
	for index, key := range keys {
		limit, limited := t.limits[kind{key.Class, key.Scope}]
		if !limited || cost > limit.Burst {
			return Never, false
		}
		if slices.Contains(keys[:index], key) {
			continue
		}
		if lack := float64(cost) - t.level(key, limit, now); lack > 0 {
			wait = max(wait, untilTokens(lack, limit.PerSecond))
		}
	}
	if wait > 0 {
		return wait, false
	}
	for index, key := range keys {
		if slices.Contains(keys[:index], key) {
			continue
		}
		level := t.level(key, t.limits[kind{key.Class, key.Scope}], now)
		spent, found := t.buckets[key]
		if !found {
			spent = &bucket{at: now}
			t.buckets[key] = spent
		}
		spent.tokens = level - float64(cost)
		if now.After(spent.at) {
			spent.at = now
		}
	}
	return 0, true
}

// Level is the tokens a key's bucket holds now: its burst when the key hasn't taken any, and zero when its class and
// scope have no limit.
func (t *Table) Level(key Key) float64 {
	limit, limited := t.limits[kind{key.Class, key.Scope}]
	if !limited {
		return 0
	}
	now := t.now()
	t.lock.Lock()
	defer t.lock.Unlock()
	return t.level(key, limit, now)
}

// level is the tokens a key's bucket holds at now, under the limit of its class and scope. A clock that went back
// refills nothing, and a bucket keeps the latest time it was filled to, so going back and on again refills nothing
// twice. The caller holds the lock.
func (t *Table) level(key Key, limit Limit, now time.Time) float64 {
	held, found := t.buckets[key]
	if !found {
		return float64(limit.Burst)
	}
	gained := max(0, now.Sub(held.at).Seconds()) * limit.PerSecond
	return min(float64(limit.Burst), held.tokens+gained)
}

// untilTokens is the wait for a bucket that gains perSecond tokens a second to gain lack more, rounded up to the
// nanosecond so that a retry after it finds them.
func untilTokens(lack, perSecond float64) time.Duration {
	nanoseconds := math.Ceil(lack * float64(time.Second) / perSecond)
	if nanoseconds >= float64(Never) {
		return Never
	}
	return time.Duration(nanoseconds)
}
