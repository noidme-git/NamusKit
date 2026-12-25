package budget_test

import (
	"encoding/json"
	"fmt"
	"math/rand/v2"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/gate/budget"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// randomLimits gives limits whose numbers a limitation can publish each off, at one, or at a number up to most, and
// whose other budgets are on or off: so a property over them meets every mix.
func randomLimits(random *rand.Rand) budget.Limits {
	number := func(most int) int {
		switch random.IntN(4) {
		case 0:
			return 0
		case 1:
			return 1
		}
		return 1 + random.IntN(most)
	}
	return budget.Limits{
		ConnectionsPerNetwork:      number(8),
		SubscriptionsPerConnection: number(30),
		FiltersPerRequest:          number(60),
		ValuesPerFilter:            number(80),
		MaxLimit:                   number(1_000),
		NewKeysPerNetwork:          budget.Rate{Count: number(20), Per: 24 * time.Hour},
	}
}

// spread gives a filter of count values spread at random over its lists (IDs, authors, kinds and two tags), with
// values in at least two of them once count is two or more: so a filter over a number of values is over it in all
// its lists together, not in any one.
func spread(random *rand.Rand, count int) nostr.Filter {
	filter := nostr.Filter{Tags: map[string][]string{}}
	for index := range count {
		list := random.IntN(5)
		if index == 1 && list == 0 {
			list = 1 + random.IntN(4)
		}
		if index == 0 {
			list = 0
		}
		switch list {
		case 0:
			filter.Kinds = append(filter.Kinds, nostr.Kind(index+1))
		case 1:
			filter.Authors = append(filter.Authors, key(index))
		case 2:
			filter.IDs = append(filter.IDs, key(index))
		case 3:
			filter.Tags["p"] = append(filter.Tags["p"], key(index))
		default:
			filter.Tags["t"] = append(filter.Tags["t"], fmt.Sprintf("topic-%d", index))
		}
	}
	return filter
}

// publishedKeys are the limitation's fields a budget keeps, by their names in NIP-11: the only ones it may publish.
var publishedKeys = []string{"max_filters", "max_filter_values", "max_subscriptions", "max_limit", "default_limit"}

// A budget publishes, as its limitation, exactly what it keeps, over limits drawn at random: each number it publishes
// it enforces, accepting a read at it and refusing one just past it, and each it leaves out it doesn't enforce,
// accepting a read far past any number. It clamps a filter's limit to the max_limit it publishes, serves a filter that
// asks for no limit the default_limit it publishes, as NIP-11 means them, and publishes no limit it doesn't keep, such
// as an event's age, its tags or its writes. So a client that keeps to the published numbers is never refused for
// them, one that goes past one always is, and one that counts what a filter is served counts what it gets.
func TestPublishedLimitsAreEnforced(t *testing.T) {
	random := rand.New(rand.NewPCG(11, 2026))
	for round := range 500 {
		limits := randomLimits(random)
		published := limits.Limitation()
		name := fmt.Sprintf("round %d (subscriptions %d, filters %d, values %d, max limit %d)", round,
			limits.SubscriptionsPerConnection, limits.FiltersPerRequest, limits.ValuesPerFilter, limits.MaxLimit)
		b, _ := newBudget(t, limits)

		document, err := json.Marshal(published)
		if err != nil {
			t.Fatalf("%s: Marshal: %v", name, err)
		}
		var fields map[string]float64
		if err := json.Unmarshal(document, &fields); err != nil {
			t.Fatalf("%s: the limitation %s isn't numbers alone: %v", name, document, err)
		}
		for field := range fields {
			if !slices.Contains(publishedKeys, field) {
				t.Errorf("%s: publishes %s, which the budget doesn't keep", name, field)
			}
		}

		reader := open(t, b, home)
		read := func(filters ...nostr.Filter) budget.Refusal {
			return reader.Read("probe", filters...).Refusal
		}
		one := nostr.Filter{Kinds: kinds(1)}
		if most := published.MaxFilters; most > 0 {
			if got := read(slices.Repeat([]nostr.Filter{one}, most)...); got != "" {
				t.Errorf("%s: %d filters, as published, refused with %q", name, most, got)
			}
			if got := read(slices.Repeat([]nostr.Filter{one}, most+1)...); got != budget.TooManyFilters {
				t.Errorf("%s: %d filters, one past max_filters, gave %q", name, most+1, got)
			}
		} else if got := read(slices.Repeat([]nostr.Filter{one}, 200)...); got != "" {
			t.Errorf("%s: no max_filters published, yet 200 filters refused with %q", name, got)
		}
		if most := published.MaxFilterValues; most > 0 {
			if got := read(spread(random, most)); got != "" {
				t.Errorf("%s: a filter of %d values, as published, refused with %q", name, most, got)
			}
			if got := read(spread(random, most+1)); got != budget.TooManyValues {
				t.Errorf("%s: a filter of %d values, one past max_filter_values, gave %q", name, most+1, got)
			}
		} else if got := read(nostr.Filter{Kinds: kinds(300), Authors: keys(300)}); got != "" {
			t.Errorf("%s: no max_filter_values published, yet a filter of 600 values refused with %q", name, got)
		}

		subscriber := open(t, b, nextHome)
		most := published.MaxSubscriptions
		opened := most
		if most == 0 {
			opened = 100
		}
		for index := range opened {
			got := subscriber.Read(fmt.Sprintf("sub-%d", index), one).Refusal
			if got != "" {
				t.Errorf("%s: subscription %d of %d, max_subscriptions %d, refused with %q", name, index+1, opened,
					most, got)
				break
			}
		}
		if most > 0 {
			if got := subscriber.Read("one-more", one).Refusal; got != budget.TooManySubscriptions {
				t.Errorf("%s: a subscription past max_subscriptions %d gave %q", name, most, got)
			}
		}

		wanted := int64(5_000)
		served, bounded := limits.ServedLimit(nostr.Filter{Limit: &wanted})
		if most := int64(published.MaxLimit); most > 0 {
			if served != min(wanted, most) || !bounded {
				t.Errorf("%s: max_limit %d, yet a filter that asks for %d is served %d (%t)", name, most, wanted,
					served, bounded)
			}
		} else if served != wanted || !bounded {
			t.Errorf("%s: no max_limit published, yet a filter that asks for %d is served %d (%t)", name, wanted,
				served, bounded)
		}
		unasked, unaskedBounded := limits.ServedLimit(nostr.Filter{})
		if most := int64(published.DefaultLimit); most > 0 {
			if unasked != most || !unaskedBounded {
				t.Errorf("%s: default_limit %d, yet a filter that asks for no limit is served %d (%t)", name, most,
					unasked, unaskedBounded)
			}
		} else if unaskedBounded {
			t.Errorf("%s: no default_limit published, yet a filter that asks for no limit is served at most %d",
				name, unasked)
		}
	}
}
