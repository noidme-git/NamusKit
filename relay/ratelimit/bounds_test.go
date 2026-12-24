package ratelimit_test

import (
	"errors"
	"strconv"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/ratelimit"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// A take may wait for its tokens up to the strictest MaxWait of the buckets it names: it reserves them and is told
// how long to wait, and a take that would wait longer is refused with the wait it would need, spending nothing.
func TestMaxWait(t *testing.T) {
	network := key("login", ratelimit.ScopeNetwork64, "a")
	everyone := key("login", ratelimit.ScopeEveryone, "")
	logins := []ratelimit.Limit{
		{Class: "login", Scope: ratelimit.ScopeNetwork64, Burst: 64, PerSecond: 2, MaxWait: 3 * time.Second},
		{Class: "login", Scope: ratelimit.ScopeEveryone, Burst: 1000, PerSecond: 50, MaxWait: 3 * time.Second},
	}
	impatient := []ratelimit.Limit{
		{Class: "login", Scope: ratelimit.ScopeNetwork64, Burst: 64, PerSecond: 2, MaxWait: 3 * time.Second},
		{Class: "login", Scope: ratelimit.ScopeEveryone, Burst: 1000, PerSecond: 50},
	}
	type take struct {
		after time.Duration
		wait  time.Duration
		ok    bool
		level float64
	}
	tests := []struct {
		name   string
		limits []ratelimit.Limit
		takes  []take
	}{
		{
			name:   "the gate's logins wait up to 3 seconds",
			limits: logins,
			takes: []take{
				{0, 500 * time.Millisecond, true, -1},
				{0, time.Second, true, -2},
				{0, 1500 * time.Millisecond, true, -3},
				{0, 2 * time.Second, true, -4},
				{0, 2500 * time.Millisecond, true, -5},
				{0, 3 * time.Second, true, -6},
				{0, 3500 * time.Millisecond, false, -6},
				{500 * time.Millisecond, 3 * time.Second, true, -6},
				{3 * time.Second, 500 * time.Millisecond, true, -1},
			},
		},
		{
			name:   "a bucket with no MaxWait lets no take wait",
			limits: impatient,
			takes:  []take{{0, 500 * time.Millisecond, false, 0}, {500 * time.Millisecond, 0, true, 0}},
		},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			table, clock := newTable(t, ratelimit.Config{Limits: test.limits})
			for range 64 {
				if wait, ok := table.Take(1, network, everyone); !ok || wait != 0 {
					t.Fatalf("Take within the burst = %v, %v; want 0, true", wait, ok)
				}
			}
			for index, step := range test.takes {
				clock.Advance(step.after)
				if wait, ok := table.Take(1, network, everyone); wait != step.wait || ok != step.ok {
					t.Fatalf("take %d past the burst = %v, %v; want %v, %v", index+1, wait, ok, step.wait, step.ok)
				}
				if got := table.Level(network); got != step.level {
					t.Fatalf("Level after take %d past the burst = %v, want %v", index+1, got, step.level)
				}
			}
		})
	}
}

// A table keeps at most MaxEntries buckets. When a new key finds it full, it forgets the full buckets, which a new
// key's bucket would equal, and then the fullest, keeping the emptiest: the keys that spent the most.
func TestMaxEntries(t *testing.T) {
	network := func(index int) ratelimit.Key {
		return key("write", ratelimit.ScopeNetwork64, strconv.Itoa(index))
	}
	table, clock := newTable(t, ratelimit.Config{
		Limits:     []ratelimit.Limit{{Class: "write", Scope: ratelimit.ScopeNetwork64, Burst: 20, PerSecond: 1}},
		MaxEntries: 16,
	})
	// Network i spends i+1 tokens, so it holds 19-i; a second on, network 0 is full again and network i holds 20-i.
	for index := range 16 {
		if _, ok := table.Take(index+1, network(index)); !ok {
			t.Fatalf("network %d's take refused", index)
		}
	}
	clock.Advance(time.Second)
	if _, ok := table.Take(20, network(16)); !ok {
		t.Fatal("a new network's take refused")
	}
	// The table made room down to 14 buckets of 16: it forgot network 0, which was full, and network 1, the
	// fullest, so network 1 holds the burst again; the rest keep what they hold.
	for index, want := range map[int]float64{0: 20, 1: 20, 2: 18, 3: 17, 9: 11, 15: 5, 16: 0} {
		if got := table.Level(network(index)); got != want {
			t.Errorf("Level of network %d = %v, want %v", index, got, want)
		}
	}
}

// NewTable refuses a MaxWait below zero and a MaxEntries below zero.
func TestNewTableRefusesBounds(t *testing.T) {
	tests := []struct {
		name   string
		config ratelimit.Config
	}{
		{"a MaxWait below zero", ratelimit.Config{Limits: []ratelimit.Limit{
			{Class: "write", Scope: ratelimit.ScopeNetwork64, Burst: 60, PerSecond: 3, MaxWait: -time.Second},
		}}},
		{"a MaxEntries below zero", ratelimit.Config{MaxEntries: -1}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			clock := testkit.NewManualClock(start())
			if _, err := ratelimit.NewTable(test.config, clock.Now); !errors.Is(err, ratelimit.ErrConfig) {
				t.Fatalf("NewTable = %v, want ErrConfig", err)
			}
		})
	}
}
