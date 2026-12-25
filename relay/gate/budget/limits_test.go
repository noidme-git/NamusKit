package budget_test

import (
	"errors"
	"reflect"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/gate/budget"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/ratelimit"
	"github.com/noidme-git/NamusKit/relay/strict"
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

// New refuses limits it can't keep with the refusals Check gives, each at its path as a profile names it, all at
// once: a number below zero, and a rate below zero or with a count it refills over no time, or less, a class's kind
// NIP-01 doesn't have, and a rate for a class of writes with neither kinds nor recipients. A rate with no count is
// off, whatever its Per, and a class with recipients and no kinds paces their events.
func TestNewRefusesLimits(t *testing.T) {
	keyer, err := ratelimit.NewKeyer(testkit.Random("budget"))
	if err != nil {
		t.Fatalf("NewKeyer: %v", err)
	}
	tests := []struct {
		name   string
		limits budget.Limits
		want   strict.Errors
	}{
		{"connections below zero", budget.Limits{ConnectionsPerNetwork: -1},
			strict.Errors{{Path: "$.connectionsPerNetwork", Problem: budget.BelowZero}}},
		{"connections per site below zero", budget.Limits{ConnectionsPerSite: -1},
			strict.Errors{{Path: "$.connectionsPerSite", Problem: budget.BelowZero}}},
		{"subscriptions below zero", budget.Limits{SubscriptionsPerConnection: -1},
			strict.Errors{{Path: "$.subscriptionsPerConnection", Problem: budget.BelowZero}}},
		{"filters below zero", budget.Limits{FiltersPerRequest: -1},
			strict.Errors{{Path: "$.filtersPerRequest", Problem: budget.BelowZero}}},
		{"values below zero", budget.Limits{ValuesPerFilter: -1},
			strict.Errors{{Path: "$.valuesPerFilter", Problem: budget.BelowZero}}},
		{"a limit below zero", budget.Limits{MaxLimit: -1},
			strict.Errors{{Path: "$.maxLimit", Problem: budget.BelowZero}}},
		{"a rate's count below zero", budget.Limits{ReadsPerNetwork: budget.Rate{Count: -1, Per: time.Second}},
			strict.Errors{{Path: "$.readsPerNetwork.count", Problem: budget.BelowZero}}},
		{"a rate over no time", budget.Limits{ReadsPerNetwork: budget.Rate{Count: 4}},
			strict.Errors{{Path: "$.readsPerNetwork.per", Problem: budget.NoTimeToRefill}}},
		{"a rate over less than no time", budget.Limits{ReadsPerNetwork: budget.Rate{Count: 4, Per: -time.Second}},
			strict.Errors{{Path: "$.readsPerNetwork.per", Problem: budget.NoTimeToRefill}}},
		{"wraps paced over no time", budget.Limits{Wraps: budget.WriteLimit{Kinds: []nostr.Kind{1059},
			PerLogin: budget.Rate{Count: 4}}}, strict.Errors{{Path: "$.wraps.perLogin.per", Problem: budget.NoTimeToRefill}}},
		{"wraps paced with no kinds", budget.Limits{Wraps: budget.WriteLimit{
			PerLogin: budget.Rate{Count: 4, Per: time.Minute}}},
			strict.Errors{{Path: "$.wraps.kinds", Problem: budget.PacesNothing}}},
		{"wraps paced per device over no time", budget.Limits{Wraps: budget.WriteLimit{Kinds: []nostr.Kind{1059},
			PerDevice: budget.Rate{Count: 4}}},
			strict.Errors{{Path: "$.wraps.perDevice.per", Problem: budget.NoTimeToRefill}}},
		{"wraps paced by a kind NIP-01 doesn't have", budget.Limits{Wraps: budget.WriteLimit{Kinds: []nostr.Kind{-1},
			PerLogin: budget.Rate{Count: 4, Per: time.Minute}}},
			strict.Errors{{Path: "$.wraps.kinds[0]", Problem: nostr.OutOfRange}}},
		{"reports paced with no kinds or recipients", budget.Limits{Reports: budget.WriteLimit{
			PerDevice: budget.Rate{Count: 4, Per: time.Hour}}},
			strict.Errors{{Path: "$.reports.kinds", Problem: budget.PacesNothing}}},
		{"reports paced per login below zero", budget.Limits{Reports: budget.WriteLimit{Kinds: []nostr.Kind{1984},
			PerLogin: budget.Rate{Count: -1, Per: time.Hour}}},
			strict.Errors{{Path: "$.reports.perLogin.count", Problem: budget.BelowZero}}},
		{"reports paced per device over no time", budget.Limits{Reports: budget.WriteLimit{Kinds: []nostr.Kind{1984},
			PerDevice: budget.Rate{Count: 4}}},
			strict.Errors{{Path: "$.reports.perDevice.per", Problem: budget.NoTimeToRefill}}},
		{"new keys per device over no time", budget.Limits{NewKeysPerDevice: budget.Rate{Count: 3}},
			strict.Errors{{Path: "$.newKeysPerDevice.per", Problem: budget.NoTimeToRefill}}},
		{"new keys per network below zero", budget.Limits{NewKeysPerNetwork: budget.Rate{Count: -1, Per: time.Hour}},
			strict.Errors{{Path: "$.newKeysPerNetwork.count", Problem: budget.BelowZero}}},
		{"two at once", budget.Limits{MaxLimit: -1, NewKeysPerDevice: budget.Rate{Count: 3}}, strict.Errors{
			{Path: "$.maxLimit", Problem: budget.BelowZero},
			{Path: "$.newKeysPerDevice.per", Problem: budget.NoTimeToRefill},
		}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			b, err := budget.New(test.limits, keyer, testkit.NewManualClock(start()).Now)
			if !errors.Is(err, budget.ErrLimits) || b != nil {
				t.Fatalf("New = %v, %v; want ErrLimits", b, err)
			}
			var got strict.Errors
			if !errors.As(err, &got) || !reflect.DeepEqual(got, test.want) {
				t.Errorf("New refused %v; want %v", err, test.want)
			}
		})
	}
	passes := []struct {
		name   string
		limits budget.Limits
	}{
		{"a rate with no count, over no time", budget.Limits{ReadsPerNetwork: budget.Rate{Per: -time.Second}}},
		{"reports paced by their recipients alone", budget.Limits{Reports: budget.WriteLimit{
			Recipients: []string{key(900)}, PerDevice: budget.Rate{Count: 5, Per: 24 * time.Hour}}}},
	}
	for _, pass := range passes {
		t.Run(pass.name, func(t *testing.T) {
			if _, err := budget.New(pass.limits, keyer, testkit.NewManualClock(start()).Now); err != nil {
				t.Fatalf("New: %v; want a budget", err)
			}
		})
	}
}
