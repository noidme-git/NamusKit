package budget_test

import (
	"errors"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/gate/budget"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/ratelimit"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// A filter is served at most MaxLimit stored events: its own limit when it's lower, and MaxLimit when it's higher or
// left out, as NIP-11's max_limit says a relay clamps it, rather than refusing it. With no number, a filter is served
// its own limit, and one that leaves it out has no bound.
func TestServedLimit(t *testing.T) {
	limit := func(value int64) *int64 { return &value }
	tests := []struct {
		name        string
		limits      budget.Limits
		filter      nostr.Filter
		want        int64
		wantBounded bool
	}{
		{"under the most", budget.Limits{MaxLimit: 500}, nostr.Filter{Limit: limit(20)}, 20, true},
		{"at the most", budget.Limits{MaxLimit: 500}, nostr.Filter{Limit: limit(500)}, 500, true},
		{"over the most", budget.Limits{MaxLimit: 500}, nostr.Filter{Limit: limit(5000)}, 500, true},
		{"none asked", budget.Limits{MaxLimit: 500}, nostr.Filter{}, 500, true},
		{"none asked for, zero", budget.Limits{MaxLimit: 500}, nostr.Filter{Limit: limit(0)}, 0, true},
		{"no most", budget.Limits{}, nostr.Filter{Limit: limit(5000)}, 5000, true},
		{"no most, none asked", budget.Limits{}, nostr.Filter{}, 0, false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, bounded := test.limits.ServedLimit(test.filter)
			if got != test.want || bounded != test.wantBounded {
				t.Errorf("ServedLimit = %d, %t; want %d, %t", got, bounded, test.want, test.wantBounded)
			}
		})
	}
}

// New refuses limits it can't keep, naming the one: a number below zero, and a rate below zero or with a count it
// refills over no time. A rate with no count is off, whatever its Per.
func TestNewRefusesLimits(t *testing.T) {
	keyer, err := ratelimit.NewKeyer(testkit.Random("budget"))
	if err != nil {
		t.Fatalf("NewKeyer: %v", err)
	}
	tests := []struct {
		name   string
		limits budget.Limits
		names  string
	}{
		{"connections below zero", budget.Limits{ConnectionsPerNetwork: -1}, "ConnectionsPerNetwork"},
		{"subscriptions below zero", budget.Limits{SubscriptionsPerConnection: -1}, "SubscriptionsPerConnection"},
		{"filters below zero", budget.Limits{FiltersPerRequest: -1}, "FiltersPerRequest"},
		{"values below zero", budget.Limits{ValuesPerFilter: -1}, "ValuesPerFilter"},
		{"a limit below zero", budget.Limits{MaxLimit: -1}, "MaxLimit"},
		{"a rate's count below zero", budget.Limits{ReadsPerNetwork: budget.Rate{Count: -1, Per: time.Second}},
			"ReadsPerNetwork"},
		{"a rate over no time", budget.Limits{ReadsPerNetwork: budget.Rate{Count: 4}}, "ReadsPerNetwork"},
		{"a rate over less than no time", budget.Limits{ReadsPerNetwork: budget.Rate{Count: 4, Per: -time.Second}},
			"ReadsPerNetwork"},
		{"wraps paced over no time", budget.Limits{Wraps: budget.WriteLimit{Kinds: []nostr.Kind{1059},
			PerLogin: budget.Rate{Count: 4}}}, "Wraps.PerLogin"},
		{"wraps paced with no kinds", budget.Limits{Wraps: budget.WriteLimit{
			PerLogin: budget.Rate{Count: 4, Per: time.Minute}}}, "Wraps"},
		{"wraps paced per device over no time", budget.Limits{Wraps: budget.WriteLimit{Kinds: []nostr.Kind{1059},
			PerDevice: budget.Rate{Count: 4}}}, "Wraps.PerDevice"},
		{"reports paced with no kinds or recipients", budget.Limits{Reports: budget.WriteLimit{
			PerDevice: budget.Rate{Count: 4, Per: time.Hour}}}, "Reports"},
		{"reports paced per login below zero", budget.Limits{Reports: budget.WriteLimit{Kinds: []nostr.Kind{1984},
			PerLogin: budget.Rate{Count: -1, Per: time.Hour}}}, "Reports.PerLogin"},
		{"reports paced per device over no time", budget.Limits{Reports: budget.WriteLimit{Kinds: []nostr.Kind{1984},
			PerDevice: budget.Rate{Count: 4}}}, "Reports.PerDevice"},
		{"new keys per device over no time", budget.Limits{NewKeysPerDevice: budget.Rate{Count: 3}},
			"NewKeysPerDevice"},
		{"new keys per network below zero", budget.Limits{NewKeysPerNetwork: budget.Rate{Count: -1, Per: time.Hour}},
			"NewKeysPerNetwork"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			b, err := budget.New(test.limits, keyer, testkit.NewManualClock(start()).Now)
			if !errors.Is(err, budget.ErrLimits) || b != nil {
				t.Fatalf("New = %v, %v; want ErrLimits", b, err)
			}
			if !strings.Contains(err.Error(), test.names) {
				t.Errorf("New's error %q doesn't name %s", err, test.names)
			}
		})
	}
	t.Run("a rate with no count, over no time", func(t *testing.T) {
		if _, err := budget.New(budget.Limits{ReadsPerNetwork: budget.Rate{Per: -time.Second}}, keyer,
			testkit.NewManualClock(start()).Now); err != nil {
			t.Fatalf("New: %v; want the rate off", err)
		}
	})
}
