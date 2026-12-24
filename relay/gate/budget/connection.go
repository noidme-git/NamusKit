package budget

import (
	"slices"
	"sync"

	"github.com/noidme-git/NamusKit/relay/geohash"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/ratelimit"
)

// Connection is one connection's share of a Budget: what it asks goes through it. Several goroutines may use it at
// once.
type Connection struct {
	budget *Budget
	// network is the keyed hash of the connection's home network.
	network string
	lock    sync.Mutex
	ended   bool
	// subscriptions are the ids of the connection's open subscriptions, while the budget counts them.
	subscriptions map[string]bool
}

// Read decides a read that opens the subscription id with filters, as package nostr's ParseFilter reads them: a REQ.
// A read of an id already open replaces its subscription (NIP-01), and a refused one ends it, as the CLOSED a relay
// answers it with says: the gate closes the subscription the relay behind it holds under that id.
//
// It refuses, in this order, so that a read refused for one spends nothing of the next: a read of more filters than
// FiltersPerRequest; a filter with a list of more values than ValuesPerFilter, or under GeohashCells, a #g value that
// isn't a cell; a read that would open one more subscription than SubscriptionsPerConnection; and a read from a
// network that has spent its ReadsPerNetwork.
func (c *Connection) Read(id string, filters ...nostr.Filter) Decision {
	c.lock.Lock()
	defer c.lock.Unlock()
	decision := checkFilters(c.budget.limits, filters)
	if decision.Refusal == "" && c.subscriptions != nil && !c.subscriptions[id] &&
		len(c.subscriptions) >= c.budget.limits.SubscriptionsPerConnection {
		decision = Decision{Refusal: TooManySubscriptions}
	}
	if decision.Refusal == "" {
		decision = c.payRead()
	}
	switch {
	case c.subscriptions == nil:
	case decision.Refusal == "":
		c.subscriptions[id] = true
	default:
		delete(c.subscriptions, id)
	}
	return decision
}

// Count decides a read that opens no subscription, with filters as Read takes them: a COUNT (NIP-45). It refuses
// what Read refuses, but for the subscriptions.
func (c *Connection) Count(filters ...nostr.Filter) Decision {
	if decision := checkFilters(c.budget.limits, filters); decision.Refusal != "" {
		return decision
	}
	return c.payRead()
}

// payRead spends one of the network's reads, when the budget paces them, and refuses with the wait until it could
// when the network has none left.
func (c *Connection) payRead() Decision {
	if !c.budget.limits.ReadsPerNetwork.on() {
		return Decision{}
	}
	key := ratelimit.Key{Class: classRead, Scope: ratelimit.ScopeNetwork64, ID: c.network}
	if wait, paid := c.budget.table.Take(1, key); !paid {
		return Decision{Refusal: ReadsTooFast, Retry: wait}
	}
	return Decision{}
}

// Write decides a write of event, as package nostr's ParseEvent reads it, from a connection logged in as logins, each
// a public key as 64 lowercase hex digits. A gift wrap, an event of one of Wraps' kinds, is paced by each key the
// connection logged in as, under Wraps.PerLogin, so it writes only while each can pay, and a refused wrap spends none
// of them. A connection logged in as no key pays nothing here: the write policy decides whether it may write at all.
func (c *Connection) Write(event nostr.Event, logins []string) Decision {
	wraps := c.budget.limits.Wraps
	if !wraps.PerLogin.on() || len(logins) == 0 || !slices.Contains(wraps.Kinds, event.Kind) {
		return Decision{}
	}
	keys := make([]ratelimit.Key, 0, len(logins))
	for _, login := range logins {
		keys = append(keys, c.budget.keyer.Key(classWrap, ratelimit.ScopePublicKey, login))
	}
	if wait, paid := c.budget.table.Take(1, keys...); !paid {
		return Decision{Refusal: TooManyWraps, Retry: wait}
	}
	return Decision{}
}

// Close ends the subscription id: on a CLOSE, or when the gate refuses a read of it before it asks the budget. Closing
// an id that isn't open does nothing.
func (c *Connection) Close(id string) {
	c.lock.Lock()
	defer c.lock.Unlock()
	delete(c.subscriptions, id)
}

// End frees the connection's place in its network, once the gate has closed it. Ending it again does nothing.
func (c *Connection) End() {
	c.lock.Lock()
	ended := c.ended
	c.ended = true
	c.lock.Unlock()
	if !ended {
		c.budget.end(c.network)
	}
}

// checkFilters is the refusal of a read's filters under limits, if they break one: too many filters, or a filter with
// a list of too many values or a #g value that isn't a cell.
func checkFilters(limits Limits, filters []nostr.Filter) Decision {
	if limits.FiltersPerRequest > 0 && len(filters) > limits.FiltersPerRequest {
		return Decision{Refusal: TooManyFilters}
	}
	for _, filter := range filters {
		if limits.ValuesPerFilter > 0 && mostValues(filter) > limits.ValuesPerFilter {
			return Decision{Refusal: TooManyValues}
		}
		if limits.GeohashCells && slices.ContainsFunc(filter.Tags["g"], isNotACell) {
			return Decision{Refusal: NotACell}
		}
	}
	return Decision{}
}

// isNotACell reports whether value isn't a geohash cell.
func isNotACell(value string) bool {
	return !geohash.Valid(value)
}

// mostValues is the most values one of filter's lists holds: its IDs, its authors, its kinds or a tag's values.
func mostValues(filter nostr.Filter) int {
	most := max(len(filter.IDs), len(filter.Authors), len(filter.Kinds))
	for _, values := range filter.Tags {
		most = max(most, len(values))
	}
	return most
}
