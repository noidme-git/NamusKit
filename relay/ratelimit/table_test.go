package ratelimit_test

import (
	"errors"
	"math"
	"strconv"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/ratelimit"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// start is the time the tests' clocks start at.
func start() time.Time {
	return time.Date(2026, 12, 23, 9, 0, 0, 0, time.UTC)
}

// key names a bucket.
func key(class ratelimit.Class, scope ratelimit.Scope, id string) ratelimit.Key {
	return ratelimit.Key{Class: class, Scope: scope, ID: id}
}

// newTable makes a table on a manual clock, failing the test when the config is refused.
func newTable(t *testing.T, config ratelimit.Config) (*ratelimit.Table, *testkit.ManualClock) {
	t.Helper()
	clock := testkit.NewManualClock(start())
	table, err := ratelimit.NewTable(config, clock.Now)
	if err != nil {
		t.Fatalf("NewTable: %v", err)
	}
	return table, clock
}

// takes is a run of takes that name the same keys.
type takes struct {
	keys  []ratelimit.Key
	count int
}

// The buckets the relay's three copies keep today, as one table. A burst passes at once; the next take is refused
// with the wait until a token, to the nanosecond; and the bucket that refuses is the strictest one named, while the
// others keep their tokens.
func TestTodaysNumbers(t *testing.T) {
	write := func(id string) ratelimit.Key { return key("write", ratelimit.ScopeNetwork64, id) }
	push64 := func(id string) ratelimit.Key { return key("push", ratelimit.ScopeNetwork64, id) }
	push48 := key("push", ratelimit.ScopeNetwork48, "site")
	login := func(id string) ratelimit.Key { return key("login", ratelimit.ScopeNetwork64, id) }
	everyone := key("login", ratelimit.ScopeEveryone, "")
	author := key("write", ratelimit.ScopePublicKey, "author")
	writes := []ratelimit.Limit{{Class: "write", Scope: ratelimit.ScopeNetwork64, Burst: 60, PerSecond: 3}}
	pushes := []ratelimit.Limit{
		{Class: "push", Scope: ratelimit.ScopeNetwork64, Burst: 60, PerSecond: 3},
		{Class: "push", Scope: ratelimit.ScopeNetwork48, Burst: 240, PerSecond: 12},
	}
	logins := []ratelimit.Limit{
		{Class: "login", Scope: ratelimit.ScopeNetwork64, Burst: 64, PerSecond: 2},
		{Class: "login", Scope: ratelimit.ScopeEveryone, Burst: 1000, PerSecond: 50},
	}
	// Fifteen networks log in 64 times each and a sixteenth 40 times: 1000 logins in all.
	var thousandLogins []takes
	for network := range 16 {
		count := 64
		if network == 15 {
			count = 40
		}
		thousandLogins = append(thousandLogins, takes{[]ratelimit.Key{login(strconv.Itoa(network)), everyone}, count})
	}
	tests := []struct {
		name    string
		limits  []ratelimit.Limit
		passes  []takes
		refused []ratelimit.Key
		retry   time.Duration
		levels  map[ratelimit.Key]float64
	}{
		{
			name:    "writes: 60, then 3 a second for a network",
			limits:  writes,
			passes:  []takes{{[]ratelimit.Key{write("a")}, 60}},
			refused: []ratelimit.Key{write("a")},
			retry:   333_333_334 * time.Nanosecond,
			levels:  map[ratelimit.Key]float64{write("a"): 0, write("b"): 60},
		},
		{
			name:   "pushes: 240, then 12 a second for a /48, stricter than a /64 it hasn't spent",
			limits: pushes,
			passes: []takes{
				{[]ratelimit.Key{push64("a"), push48}, 60},
				{[]ratelimit.Key{push64("b"), push48}, 60},
				{[]ratelimit.Key{push64("c"), push48}, 60},
				{[]ratelimit.Key{push64("d"), push48}, 60},
			},
			refused: []ratelimit.Key{push64("e"), push48},
			retry:   83_333_334 * time.Nanosecond,
			levels:  map[ratelimit.Key]float64{push64("a"): 0, push64("e"): 60, push48: 0},
		},
		{
			name:    "pushes: 60, then 3 a second for a /64, stricter than its /48",
			limits:  pushes,
			passes:  []takes{{[]ratelimit.Key{push64("a"), push48}, 60}},
			refused: []ratelimit.Key{push64("a"), push48},
			retry:   333_333_334 * time.Nanosecond,
			levels:  map[ratelimit.Key]float64{push64("a"): 0, push48: 180},
		},
		{
			name:    "logins: 64, then 2 a second for a network",
			limits:  logins,
			passes:  []takes{{[]ratelimit.Key{login("a"), everyone}, 64}},
			refused: []ratelimit.Key{login("a"), everyone},
			retry:   500 * time.Millisecond,
			levels:  map[ratelimit.Key]float64{login("a"): 0, everyone: 936},
		},
		{
			name:    "logins: 1000, then 50 a second for everyone",
			limits:  logins,
			passes:  thousandLogins,
			refused: []ratelimit.Key{login("16"), everyone},
			retry:   20 * time.Millisecond,
			levels:  map[ratelimit.Key]float64{login("16"): 64, everyone: 0},
		},
		{
			name:    "an author: 20, then 0.2 a second",
			limits:  []ratelimit.Limit{{Class: "write", Scope: ratelimit.ScopePublicKey, Burst: 20, PerSecond: 0.2}},
			passes:  []takes{{[]ratelimit.Key{author}, 20}},
			refused: []ratelimit.Key{author},
			retry:   5 * time.Second,
			levels:  map[ratelimit.Key]float64{author: 0},
		},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			table, clock := newTable(t, ratelimit.Config{Limits: test.limits})
			for _, run := range test.passes {
				for range run.count {
					if wait, ok := table.Take(1, run.keys...); !ok || wait != 0 {
						t.Fatalf("Take(%v) = %v, %v; want 0, true", run.keys, wait, ok)
					}
				}
			}
			if wait, ok := table.Take(1, test.refused...); ok || wait != test.retry {
				t.Fatalf("Take(%v) past the burst = %v, %v; want %v, false", test.refused, wait, ok, test.retry)
			}
			for named, want := range test.levels {
				if got := table.Level(named); got != want {
					t.Errorf("Level(%v) after the refusal = %v, want %v", named, got, want)
				}
			}
			clock.Advance(test.retry - time.Nanosecond)
			if wait, ok := table.Take(1, test.refused...); ok {
				t.Fatalf("Take a nanosecond before the retry = %v, true; want a refusal", wait)
			}
			clock.Advance(time.Nanosecond)
			if wait, ok := table.Take(1, test.refused...); !ok || wait != 0 {
				t.Fatalf("Take at the retry = %v, %v; want 0, true", wait, ok)
			}
		})
	}
}

// Take refuses with Never what no wait lets through, and spends nothing when it refuses.
func TestTakeRefusals(t *testing.T) {
	network := key("write", ratelimit.ScopeNetwork64, "a")
	tests := []struct {
		name string
		cost int
		keys []ratelimit.Key
	}{
		{"a cost over the burst", 61, []ratelimit.Key{network}},
		{"a cost below one", 0, []ratelimit.Key{network}},
		{"a negative cost", -5, []ratelimit.Key{network}},
		{"no keys", 1, nil},
		{"a class with no limit", 1, []ratelimit.Key{key("read", ratelimit.ScopeNetwork64, "a")}},
		{"a scope with no limit", 1, []ratelimit.Key{network, key("write", ratelimit.ScopeNetwork48, "a")}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			table, _ := newTable(t, ratelimit.Config{Limits: []ratelimit.Limit{
				{Class: "write", Scope: ratelimit.ScopeNetwork64, Burst: 60, PerSecond: 3},
			}})
			if wait, ok := table.Take(test.cost, test.keys...); ok || wait != ratelimit.Never {
				t.Fatalf("Take(%d, %v) = %v, %v; want Never, false", test.cost, test.keys, wait, ok)
			}
			if got := table.Level(network); got != 60 {
				t.Fatalf("Level after the refusal = %v, want 60: nothing spent", got)
			}
		})
	}
}

// A take costs as many tokens as it says, a key named twice pays once, and a bucket refills to its burst and no
// further.
func TestTakeCostsAndRefills(t *testing.T) {
	network := key("upload", ratelimit.ScopeNetwork64, "a")
	table, clock := newTable(t, ratelimit.Config{Limits: []ratelimit.Limit{
		{Class: "upload", Scope: ratelimit.ScopeNetwork64, Burst: 60, PerSecond: 3},
	}})
	if wait, ok := table.Take(10, network, network); !ok || wait != 0 {
		t.Fatalf("Take(10) = %v, %v; want 0, true", wait, ok)
	}
	if got := table.Level(network); got != 50 {
		t.Fatalf("Level after a take of 10 named twice = %v, want 50", got)
	}
	if wait, ok := table.Take(51, network); ok || wait != 333_333_334*time.Nanosecond {
		t.Fatalf("Take(51) of 50 = %v, %v; want 333.333334ms, false", wait, ok)
	}
	clock.Advance(2 * time.Second)
	if got := table.Level(network); got != 56 {
		t.Fatalf("Level two seconds on = %v, want 56", got)
	}
	clock.Advance(time.Hour)
	if got := table.Level(network); got != 60 {
		t.Fatalf("Level an hour on = %v, want the burst, 60", got)
	}
	if got := table.Level(key("upload", ratelimit.ScopeNetwork64, "never-seen")); got != 60 {
		t.Fatalf("Level of a key never taken = %v, want the burst, 60", got)
	}
	if got := table.Level(key("download", ratelimit.ScopeNetwork64, "a")); got != 0 {
		t.Fatalf("Level of a class with no limit = %v, want 0", got)
	}
}

// NewTable refuses a limit that could never pass a take, or that names a class and scope twice.
func TestNewTableRefuses(t *testing.T) {
	limit := func(change func(*ratelimit.Limit)) []ratelimit.Limit {
		valid := ratelimit.Limit{Class: "write", Scope: ratelimit.ScopeNetwork64, Burst: 60, PerSecond: 3}
		change(&valid)
		return []ratelimit.Limit{valid}
	}
	tests := []struct {
		name    string
		config  ratelimit.Config
		noClock bool
	}{
		{"no clock", ratelimit.Config{Limits: limit(func(*ratelimit.Limit) {})}, true},
		{"no class", ratelimit.Config{Limits: limit(func(l *ratelimit.Limit) { l.Class = "" })}, false},
		{"no scope", ratelimit.Config{Limits: limit(func(l *ratelimit.Limit) { l.Scope = "" })}, false},
		{"a burst of zero", ratelimit.Config{Limits: limit(func(l *ratelimit.Limit) { l.Burst = 0 })}, false},
		{"no rate", ratelimit.Config{Limits: limit(func(l *ratelimit.Limit) { l.PerSecond = 0 })}, false},
		{"a negative rate", ratelimit.Config{Limits: limit(func(l *ratelimit.Limit) { l.PerSecond = -1 })}, false},
		{"a rate that isn't a number", ratelimit.Config{Limits: limit(func(l *ratelimit.Limit) {
			l.PerSecond = math.NaN()
		})}, false},
		{"an infinite rate", ratelimit.Config{Limits: limit(func(l *ratelimit.Limit) {
			l.PerSecond = math.Inf(1)
		})}, false},
		{"a class and scope twice", ratelimit.Config{Limits: []ratelimit.Limit{
			{Class: "write", Scope: ratelimit.ScopeNetwork64, Burst: 60, PerSecond: 3},
			{Class: "write", Scope: ratelimit.ScopeNetwork64, Burst: 30, PerSecond: 1},
		}}, false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			now := testkit.NewManualClock(start()).Now
			if test.noClock {
				now = nil
			}
			if _, err := ratelimit.NewTable(test.config, now); !errors.Is(err, ratelimit.ErrConfig) {
				t.Fatalf("NewTable = %v, want ErrConfig", err)
			}
		})
	}
}

// Several goroutines may take from one table at once, and the burst passes exactly once between them.
func TestTakeFromManyGoroutines(t *testing.T) {
	network := key("write", ratelimit.ScopeNetwork64, "a")
	table, _ := newTable(t, ratelimit.Config{Limits: []ratelimit.Limit{
		{Class: "write", Scope: ratelimit.ScopeNetwork64, Burst: 500, PerSecond: 3},
	}})
	passed := make(chan int)
	for range 8 {
		go func() {
			count := 0
			for range 100 {
				if _, ok := table.Take(1, network); ok {
					count++
				}
			}
			passed <- count
		}()
	}
	total := 0
	for range 8 {
		total += <-passed
	}
	if total != 500 {
		t.Fatalf("%d takes of 800 passed, want the burst, 500", total)
	}
}
