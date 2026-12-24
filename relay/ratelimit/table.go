// Package ratelimit paces work by token buckets. A bucket holds a burst of tokens at once and gains more at a steady
// rate a second, never more than the burst. A Table keeps a bucket for each key it meets, by the limit its config
// gives the key's class and scope; a take that names several keys passes only when every one of their buckets can
// pay, so the strictest bucket decides, and a refusal says how long until all of them can: the retry hint.
//
// Level: molecule.
package ratelimit

import (
	"cmp"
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
	// ScopeNetwork64 is a home network: an IPv6 /64, or an IPv4 address, the home Networks gives.
	ScopeNetwork64 Scope = "net64"
	// ScopeNetwork48 is a site's networks: an IPv6 /48, or an IPv4 address, the site Networks gives.
	ScopeNetwork48 Scope = "net48"
	// ScopePublicKey is one public key, such as an event's author.
	ScopePublicKey Scope = "key"
	// ScopeEveryone is one bucket every taker shares. Its keys leave the ID empty.
	ScopeEveryone Scope = "all"
)

// Key names one bucket: the class it paces, the scope of its ID, and the ID. A Keyer makes keys whose IDs hold no
// address or public key in clear.
type Key struct {
	Class Class
	Scope Scope
	ID    string
}

// Limit is the bucket each key of one class and scope gets: Burst tokens at once, then PerSecond more each second,
// never more than Burst. MaxWait is the longest a take may wait for this bucket's tokens, which pacing uses: a take
// that would wait longer is refused. Zero lets no take wait.
type Limit struct {
	Class     Class
	Scope     Scope
	Burst     int
	PerSecond float64
	MaxWait   time.Duration
}

// Config is a table's limits, one for each class and scope it paces, and the most buckets it keeps at once. Zero
// MaxEntries keeps DefaultMaxEntries. MaxEntries is at least the keys one take names, or that take holds more.
type Config struct {
	Limits     []Limit
	MaxEntries int
}

// DefaultMaxEntries is the most buckets a table keeps at once when its config doesn't say.
const DefaultMaxEntries = 1 << 16

// Never is the wait Take gives for what no wait lets through.
const Never = time.Duration(math.MaxInt64)

// Error is a refusal of this package's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

// ErrConfig is a config, or a missing clock, that NewTable refuses. The error that wraps it says what's wrong, and
// names the limit when the problem is in one.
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

// Table keeps a bucket for each key it meets, up to its config's MaxEntries. When a new key finds it full, it
// forgets every full bucket, which a new key's bucket would equal, and then the fullest, keeping the emptiest, until
// an eighth of its room is free. Several goroutines may use it at once.
type Table struct {
	now        func() time.Time
	limits     map[kind]Limit
	maxEntries int
	lock       sync.Mutex
	buckets    map[Key]*bucket
}

// NewTable makes a table that paces by the config's limits on the clock now. It refuses no clock, a limit without a
// class or a scope, with a burst below 1, a rate a second that isn't a number above zero or a MaxWait below zero, a
// class and scope given twice, and a MaxEntries below zero.
func NewTable(config Config, now func() time.Time) (*Table, error) {
	if now == nil {
		return nil, fmt.Errorf("%w: no clock", ErrConfig)
	}
	if config.MaxEntries < 0 {
		return nil, fmt.Errorf("%w: a MaxEntries below zero", ErrConfig)
	}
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
		case limit.MaxWait < 0:
			problem = "a MaxWait below zero"
		}
		if _, given := limits[kind{limit.Class, limit.Scope}]; given && problem == "" {
			problem = "a class and scope given before"
		}
		if problem != "" {
			return nil, fmt.Errorf("%w: limit %d (%q, %q): %s", ErrConfig, index, limit.Class, limit.Scope, problem)
		}
		limits[kind{limit.Class, limit.Scope}] = limit
	}
	maxEntries := config.MaxEntries
	if maxEntries == 0 {
		maxEntries = DefaultMaxEntries
	}
	return &Table{now: now, limits: limits, maxEntries: maxEntries, buckets: map[Key]*bucket{}}, nil
}

// Take spends cost tokens from the bucket of every key it's given. The wait is how long until every one of those
// buckets holds the cost: the strictest bucket decides. When the wait is zero, or no longer than the smallest
// MaxWait of the keys' limits, Take spends the tokens and passes: the taker goes after the wait, and a bucket that
// lent tokens ahead of time holds fewer than none until it earns them back. Otherwise it spends nothing and refuses,
// and the wait is the retry hint. A key given twice pays once. A key's first take finds its bucket full.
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
	patience := Never
	fresh := 0
	for index, key := range keys {
		limit, limited := t.limits[kind{key.Class, key.Scope}]
		if !limited || cost > limit.Burst {
			return Never, false
		}
		patience = min(patience, limit.MaxWait)
		if slices.Contains(keys[:index], key) {
			continue
		}
		if _, found := t.buckets[key]; !found {
			fresh++
		}
		if lack := float64(cost) - t.level(key, limit, now); lack > 0 {
			wait = max(wait, untilTokens(lack, limit.PerSecond))
		}
	}
	if wait > patience {
		return wait, false
	}
	if len(t.buckets)+fresh > t.maxEntries {
		t.makeRoom(now, fresh, keys)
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
	return wait, true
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

// makeRoom forgets buckets until fresh more fit with an eighth of the room free: first every full bucket, then the
// fullest for its burst, and of buckets equally full, the first in the keys' order. It keeps the buckets of the keys
// a take names. The caller holds the lock.
func (t *Table) makeRoom(now time.Time, fresh int, keep []Key) {
	type held struct {
		key  Key
		fill float64
	}
	var partial []held
	for key := range t.buckets {
		if slices.Contains(keep, key) {
			continue
		}
		limit := t.limits[kind{key.Class, key.Scope}]
		level := t.level(key, limit, now)
		if level >= float64(limit.Burst) {
			delete(t.buckets, key)
			continue
		}
		partial = append(partial, held{key, level / float64(limit.Burst)})
	}
	target := t.maxEntries - max(fresh, t.maxEntries/8)
	if len(t.buckets) <= target {
		return
	}
	slices.SortFunc(partial, func(a, b held) int {
		if a.fill != b.fill {
			return cmp.Compare(b.fill, a.fill)
		}
		return cmp.Or(cmp.Compare(a.key.Class, b.key.Class), cmp.Compare(a.key.Scope, b.key.Scope),
			cmp.Compare(a.key.ID, b.key.ID))
	})
	for _, fullest := range partial {
		if len(t.buckets) <= target {
			break
		}
		delete(t.buckets, fullest.key)
	}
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
