package budget_test

import (
	"fmt"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/gate/budget"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// geohashAlphabet is geohash's base 32, which the tests' cells are written in.
const geohashAlphabet = "0123456789bcdefghjkmnpqrstuvwxyz"

// cells gives count distinct cells of length 5, each in the box "tdr" names: an area query's covering, as a client
// writes it in #g.
func cells(count int) []string {
	found := make([]string, 0, count)
	for index := range count {
		found = append(found, "tdr"+string(geohashAlphabet[index/32%32])+string(geohashAlphabet[index%32]))
	}
	return found
}

// key gives the public key at index, as 64 lowercase hex digits: each index below 4,096 has its own.
func key(index int) string {
	return fmt.Sprintf("%063x", index) + "a"
}

// keys gives count distinct public keys.
func keys(count int) []string {
	found := make([]string, 0, count)
	for index := range count {
		found = append(found, key(index))
	}
	return found
}

// kinds gives count distinct kinds, from 1.
func kinds(count int) []nostr.Kind {
	found := make([]nostr.Kind, 0, count)
	for index := range count {
		found = append(found, nostr.Kind(index+1))
	}
	return found
}

// A filter holds at most ValuesPerFilter values in all its lists together: its IDs, its authors, its kinds and every
// tag's values, as a client reads NIP-11's max_filter_values. A 121-cell covering is refused at 64, a 64-cell one
// passes, and so does an area query of a kind, a topic and 62 cells; one more value in any list is refused. A client
// with more splits a list over several filters, which match what the one would, so the 121 cells pass as two filters
// of 61 and 60. Every filter of a request is checked, and with no number, none is.
func TestValuesPerFilter(t *testing.T) {
	limits := budget.Limits{ValuesPerFilter: 64}
	tests := []struct {
		name    string
		limits  budget.Limits
		filters []nostr.Filter
		want    budget.Decision
	}{
		{"a 121-cell covering", limits, []nostr.Filter{{Tags: map[string][]string{"g": cells(121)}}},
			budget.Decision{Refusal: budget.TooManyValues}},
		{"a 64-cell covering", limits, []nostr.Filter{{Tags: map[string][]string{"g": cells(64)}}}, budget.Decision{}},
		{"65 cells", limits, []nostr.Filter{{Tags: map[string][]string{"g": cells(65)}}},
			budget.Decision{Refusal: budget.TooManyValues}},
		{"65 authors", limits, []nostr.Filter{{Authors: keys(65)}}, budget.Decision{Refusal: budget.TooManyValues}},
		{"65 IDs", limits, []nostr.Filter{{IDs: keys(65)}}, budget.Decision{Refusal: budget.TooManyValues}},
		{"65 kinds", limits, []nostr.Filter{{Kinds: kinds(65)}}, budget.Decision{Refusal: budget.TooManyValues}},
		{"65 recipients", limits, []nostr.Filter{{Tags: map[string][]string{"p": keys(65)}}},
			budget.Decision{Refusal: budget.TooManyValues}},
		{"64 across three lists", limits,
			[]nostr.Filter{{Kinds: kinds(1), Tags: map[string][]string{"t": {"cars"}, "g": cells(62)}}},
			budget.Decision{}},
		{"65 across three lists", limits,
			[]nostr.Filter{{Kinds: kinds(1), Tags: map[string][]string{"t": {"cars"}, "g": cells(63)}}},
			budget.Decision{Refusal: budget.TooManyValues}},
		{"64 in each of three lists", limits,
			[]nostr.Filter{{Authors: keys(64), Kinds: kinds(64), Tags: map[string][]string{"g": cells(64)}}},
			budget.Decision{Refusal: budget.TooManyValues}},
		{"121 cells as two filters", limits, []nostr.Filter{
			{Tags: map[string][]string{"g": cells(121)[:61]}},
			{Tags: map[string][]string{"g": cells(121)[61:]}},
		}, budget.Decision{}},
		{"the second filter over", limits,
			[]nostr.Filter{{Kinds: kinds(1)}, {Tags: map[string][]string{"g": cells(121)}}},
			budget.Decision{Refusal: budget.TooManyValues}},
		{"no number", budget.Limits{}, []nostr.Filter{{Tags: map[string][]string{"g": cells(121)}}},
			budget.Decision{}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			b, _ := newBudget(t, test.limits)
			connection := open(t, b, home)
			if got := connection.Read("feed", test.filters...); got != test.want {
				t.Errorf("Read = %+v, want %+v", got, test.want)
			}
		})
	}
}

// filters gives count filters, each of one kind.
func filters(count int) []nostr.Filter {
	found := make([]nostr.Filter, 0, count)
	for index := range count {
		found = append(found, nostr.Filter{Kinds: []nostr.Kind{nostr.Kind(index + 1)}})
	}
	return found
}

// A read holds at most FiltersPerRequest filters, and with no number, any.
func TestFiltersPerRequest(t *testing.T) {
	tests := []struct {
		name    string
		limits  budget.Limits
		filters []nostr.Filter
		want    budget.Decision
	}{
		{"50 filters", budget.Limits{FiltersPerRequest: 50}, filters(50), budget.Decision{}},
		{"51 filters", budget.Limits{FiltersPerRequest: 50}, filters(51), budget.Decision{Refusal: budget.TooManyFilters}},
		{"one filter of one", budget.Limits{FiltersPerRequest: 1}, filters(1), budget.Decision{}},
		{"two filters of one", budget.Limits{FiltersPerRequest: 1}, filters(2),
			budget.Decision{Refusal: budget.TooManyFilters}},
		{"no number", budget.Limits{}, filters(200), budget.Decision{}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			b, _ := newBudget(t, test.limits)
			if got := open(t, b, home).Read("feed", test.filters...); got != test.want {
				t.Errorf("Read = %+v, want %+v", got, test.want)
			}
		})
	}
}

// A connection holds at most SubscriptionsPerConnection open at once. A read of an open subscription's id replaces it
// (NIP-01), and Close ends one; so does a refused read of its id, as the CLOSED a relay answers it with says. Another
// connection, even from the same network, holds its own, and with no number, a connection holds any.
func TestSubscriptionsPerConnection(t *testing.T) {
	refused := budget.Decision{Refusal: budget.TooManySubscriptions}
	feed := nostr.Filter{Kinds: kinds(1)}
	tooWide := nostr.Filter{Tags: map[string][]string{"g": cells(121)}}
	b, _ := newBudget(t, budget.Limits{SubscriptionsPerConnection: 2, ValuesPerFilter: 64})
	connection := open(t, b, home)
	steps := []struct {
		name   string
		id     string
		filter nostr.Filter
		close  bool
		want   budget.Decision
	}{
		{"the first", "a", feed, false, budget.Decision{}},
		{"the second", "b", feed, false, budget.Decision{}},
		{"a third", "c", feed, false, refused},
		{"the first again, replacing it", "a", feed, false, budget.Decision{}},
		{"the first closed", "a", nostr.Filter{}, true, budget.Decision{}},
		{"a third, once the first closed", "c", feed, false, budget.Decision{}},
		{"a fourth", "d", feed, false, refused},
		{"the second, refused for its values", "b", tooWide, false, budget.Decision{Refusal: budget.TooManyValues}},
		{"a fourth, once the second was refused", "d", feed, false, budget.Decision{}},
		{"an id that isn't open, closed", "e", nostr.Filter{}, true, budget.Decision{}},
		{"a fifth", "e", feed, false, refused},
	}
	for _, step := range steps {
		if step.close {
			connection.Close(step.id)
			continue
		}
		if got := connection.Read(step.id, step.filter); got != step.want {
			t.Errorf("%s: Read(%q) = %+v, want %+v", step.name, step.id, got, step.want)
		}
	}
	if got := open(t, b, sameHome).Read("a", feed); got != (budget.Decision{}) {
		t.Errorf("another connection from the network: Read = %+v, want it to pass", got)
	}

	t.Run("no number", func(t *testing.T) {
		b, _ := newBudget(t, budget.Limits{})
		connection := open(t, b, home)
		for index := range 100 {
			if got := connection.Read(string(rune('a'+index%26))+string(rune('a'+index/26)), feed); got !=
				(budget.Decision{}) {
				t.Fatalf("read %d: Read = %+v, want it to pass", index, got)
			}
		}
	})
}

// A network reads at most ReadsPerNetwork: a burst of reads at once, then more as time passes, shared by every
// connection in it, a REQ or a COUNT alike. A read over the pace is refused with the wait until the network may read
// again, to the nanosecond; another network reads on its own; a read the budget refuses for its filters or its
// subscriptions spends nothing; and one refused for the pace ends its subscription.
func TestReadsPerNetwork(t *testing.T) {
	feed := nostr.Filter{Kinds: kinds(1)}
	tooWide := nostr.Filter{Tags: map[string][]string{"g": cells(121)}}
	tooFast := func(retry time.Duration) budget.Decision {
		return budget.Decision{Refusal: budget.ReadsTooFast, Retry: retry}
	}
	// Four reads at once, then two a second.
	b, clock := newBudget(t, budget.Limits{ReadsPerNetwork: budget.Rate{Count: 4, Per: 2 * time.Second},
		ValuesPerFilter: 64, SubscriptionsPerConnection: 2})
	first, second := open(t, b, home), open(t, b, sameHome)
	steps := []struct {
		name    string
		advance time.Duration
		read    func() budget.Decision
		want    budget.Decision
	}{
		{"a first read", 0, func() budget.Decision { return first.Read("a", feed) }, budget.Decision{}},
		{"a count", 0, func() budget.Decision { return first.Count(feed) }, budget.Decision{}},
		{"a read refused for its values", 0, func() budget.Decision { return second.Read("a", tooWide) },
			budget.Decision{Refusal: budget.TooManyValues}},
		{"a count refused for its values", 0, func() budget.Decision { return second.Count(tooWide) },
			budget.Decision{Refusal: budget.TooManyValues}},
		{"a read from the other connection", 0, func() budget.Decision { return second.Read("a", feed) },
			budget.Decision{}},
		{"a second subscription", 0, func() budget.Decision { return first.Read("b", feed) }, budget.Decision{}},
		{"a third, refused for the subscriptions", 0, func() budget.Decision { return first.Read("c", feed) },
			budget.Decision{Refusal: budget.TooManySubscriptions}},
		{"a fifth read", 0, func() budget.Decision { return second.Read("b", feed) }, tooFast(500 * time.Millisecond)},
		{"a count over the pace", 0, func() budget.Decision { return first.Count(feed) },
			tooFast(500 * time.Millisecond)},
		{"a read from another network", 0, func() budget.Decision { return open(t, b, nextHome).Read("a", feed) },
			budget.Decision{}},
		{"a read a quarter-second on", 250 * time.Millisecond,
			func() budget.Decision { return first.Read("a", feed) }, tooFast(250 * time.Millisecond)},
		{"a read once a token is back", 250 * time.Millisecond,
			func() budget.Decision { return second.Read("b", feed) }, budget.Decision{}},
		{"another read", 0, func() budget.Decision { return first.Read("a", feed) }, tooFast(500 * time.Millisecond)},
		{"a third subscription, once the pace ended the first", 500 * time.Millisecond,
			func() budget.Decision { return first.Read("c", feed) }, budget.Decision{}},
	}
	for _, step := range steps {
		clock.Advance(step.advance)
		if got := step.read(); got != step.want {
			t.Errorf("%s: got %+v, want %+v", step.name, got, step.want)
		}
	}
}

// A site reads at most ReadsPerSite, from all its networks together, beside each network's ReadsPerNetwork: a read
// pays its network's bucket and its site's together, or neither, and one refused waits for the bucket that refused.
// Another site reads on its own.
func TestReadsPerSite(t *testing.T) {
	feed := nostr.Filter{Kinds: kinds(1)}
	// Two reads at once for a network, then two a second; three for a site, then three a second.
	b, _ := newBudget(t, budget.Limits{ReadsPerNetwork: budget.Rate{Count: 2, Per: time.Second},
		ReadsPerSite: budget.Rate{Count: 3, Per: time.Second}})
	atHome, nextDoor := open(t, b, home), open(t, b, nextHome)
	steps := []struct {
		name string
		read func() budget.Decision
		want time.Duration // the retry of a refusal; 0 for a pass
	}{
		{"a first read", func() budget.Decision { return atHome.Read("a", feed) }, 0},
		{"a count", func() budget.Decision { return atHome.Count(feed) }, 0},
		{"a third from the network: the network's spent", func() budget.Decision { return atHome.Read("b", feed) },
			500 * time.Millisecond},
		{"next door: the site's third is still there", func() budget.Decision { return nextDoor.Read("a", feed) }, 0},
		{"next door again: the site's spent", func() budget.Decision { return nextDoor.Count(feed) }, time.Second / 3},
		{"from another site", func() budget.Decision { return open(t, b, nextSite).Read("a", feed) }, 0},
	}
	for _, step := range steps {
		got := step.read()
		if step.want == 0 && got != (budget.Decision{}) ||
			step.want != 0 && !paced(got, budget.ReadsTooFast, step.want) {
			t.Errorf("%s: got %+v, want a retry of %v", step.name, got, step.want)
		}
	}
}

// With GeohashCells, each value a filter gives for #g is a geohash cell: 1 to 12 characters of geohash's alphabet, in
// lower case. A count or a read with another is refused with restricted; a filter with no #g, or another tag, is left
// alone; and without GeohashCells, any value passes.
func TestGeohashCells(t *testing.T) {
	cellsOnly := budget.Limits{GeohashCells: true}
	notACell := budget.Decision{Refusal: budget.NotACell}
	g := func(values ...string) nostr.Filter { return nostr.Filter{Tags: map[string][]string{"g": values}} }
	tests := []struct {
		name    string
		limits  budget.Limits
		filters []nostr.Filter
		want    budget.Decision
	}{
		{"a covering", cellsOnly, []nostr.Filter{g(cells(9)...)}, budget.Decision{}},
		{"one character", cellsOnly, []nostr.Filter{g("u")}, budget.Decision{}},
		{"twelve characters", cellsOnly, []nostr.Filter{g("u4pruydqqvj8")}, budget.Decision{}},
		{"in upper case", cellsOnly, []nostr.Filter{g("TDR1")}, notACell},
		{"a letter geohash leaves out", cellsOnly, []nostr.Filter{g("tdra")}, notACell},
		{"empty", cellsOnly, []nostr.Filter{g("")}, notACell},
		{"thirteen characters", cellsOnly, []nostr.Filter{g("u4pruydqqvj8x")}, notACell},
		{"a channel's name", cellsOnly, []nostr.Filter{g("#general")}, notACell},
		{"one bad among cells", cellsOnly, []nostr.Filter{g(append(cells(5), "tdr i")...)}, notACell},
		{"in the second filter", cellsOnly, []nostr.Filter{g("tdr1"), g("TDR1")}, notACell},
		{"another tag", cellsOnly, []nostr.Filter{{Tags: map[string][]string{"t": {"TDR1"}}}}, budget.Decision{}},
		{"the tag G, not g", cellsOnly, []nostr.Filter{{Tags: map[string][]string{"G": {"TDR1"}}}}, budget.Decision{}},
		{"no #g", cellsOnly, []nostr.Filter{{Kinds: kinds(1)}}, budget.Decision{}},
		{"without GeohashCells", budget.Limits{}, []nostr.Filter{g("TDR1")}, budget.Decision{}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			b, _ := newBudget(t, test.limits)
			connection := open(t, b, home)
			if got := connection.Count(test.filters...); got != test.want {
				t.Errorf("Count = %+v, want %+v", got, test.want)
			}
			if got := connection.Read("area", test.filters...); got != test.want {
				t.Errorf("Read = %+v, want %+v", got, test.want)
			}
		})
	}
}
