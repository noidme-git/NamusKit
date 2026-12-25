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
	// network is the keyed hash of the connection's network.
	network string
	// site is the keyed hash of the connection's site.
	site  string
	lock  sync.Mutex
	ended bool
	// subscriptions are the ids of the connection's open subscriptions, while the budget counts them.
	subscriptions map[string]bool
}

// Read decides a read that opens the subscription id with filters, as package nostr's ParseFilter reads them: a REQ.
// A read of an id already open replaces its subscription (NIP-01), and a refused one ends it, as the CLOSED a relay
// answers it with says: the gate closes the subscription the relay behind it holds under that id.
//
// It refuses, in this order, so that a read refused for one spends nothing of the next: a read of more filters than
// FiltersPerRequest; a filter of more values than ValuesPerFilter, in all its lists together, or under GeohashCells,
// a #g value that isn't a cell; a read that would open one more subscription than SubscriptionsPerConnection; and a
// read from a network that has spent its ReadsPerNetwork, or a site its ReadsPerSite, which a read pays together or
// not at all.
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

// payRead spends one of the network's reads and one of the site's, for those the budget paces, and refuses with the
// wait until it could when either has none left.
func (c *Connection) payRead() Decision {
	limits := c.budget.limits
	keys := c.placeKeys(classRead, limits.ReadsPerNetwork, limits.ReadsPerSite)
	if len(keys) == 0 {
		return Decision{}
	}
	if wait, paid := c.budget.table.Take(1, keys...); !paid {
		return Decision{Refusal: ReadsTooFast, Retry: wait}
	}
	return Decision{}
}

// placeKeys are the buckets of class the connection's network and site pay from: its network's under perNetwork and
// its site's under perSite, for those that are on.
func (c *Connection) placeKeys(class ratelimit.Class, perNetwork, perSite Rate) []ratelimit.Key {
	var keys []ratelimit.Key
	if perNetwork.on() {
		keys = append(keys, ratelimit.Key{Class: class, Scope: ratelimit.ScopeNetwork64, ID: c.network})
	}
	if perSite.on() {
		keys = append(keys, ratelimit.Key{Class: class, Scope: ratelimit.ScopeNetwork48, ID: c.site})
	}
	return keys
}

// Write decides a write of event, as package nostr's ParseEvent reads it, from a connection logged in as logins, each
// a public key as 64 lowercase hex digits, and whose attestation names device: the keyed hash package bans'
// DeviceValue gives of the device's ID, or "" for a connection with none. An event in a class of writes the limits
// pace, a gift wrap or a report, is paced by each key the connection logged in as and by its device, under the
// class's PerLogin and PerDevice, and an event in both classes pays both. It's written only while every one of those
// can pay, and a refused write spends none of them. A connection logged in as no key pays nothing per login, and one
// with no device nothing per device: the write policy and its attestation rules decide whether it may write at all.
func (c *Connection) Write(event nostr.Event, logins []string, device string) Decision {
	type paying struct {
		class writeClass
		keys  []ratelimit.Key
	}
	var classes []paying
	var keys []ratelimit.Key
	for _, class := range c.budget.limits.writeClasses() {
		if !class.limit.holds(event) {
			continue
		}
		if classKeys := c.budget.writeKeys(class, logins, device); len(classKeys) > 0 {
			classes = append(classes, paying{class, classKeys})
			keys = append(keys, classKeys...)
		}
	}
	if len(keys) == 0 {
		return Decision{}
	}
	wait, paid := c.budget.table.Take(1, keys...)
	if paid {
		return Decision{}
	}
	refusal := classes[0].class.refusal
	for _, class := range classes {
		if slices.ContainsFunc(class.keys, c.budget.spent) {
			refusal = class.class.refusal
			break
		}
	}
	return Decision{Refusal: refusal, Retry: wait}
}

// NewKey decides a login, on this connection, as a key that has never logged in to the relay, from a device as Write
// takes it: the gate asks it of a key its record of logins hasn't seen. It's paced by the connection's network under
// NewKeysPerNetwork, by its site under NewKeysPerSite and by its device under NewKeysPerDevice, together or not at
// all, and a connection with no device pays nothing per device.
func (c *Connection) NewKey(device string) Decision {
	limits := c.budget.limits
	keys := c.placeKeys(classNewKey, limits.NewKeysPerNetwork, limits.NewKeysPerSite)
	if limits.NewKeysPerDevice.on() && device != "" {
		keys = append(keys, c.budget.keyer.Key(classNewKey, scopeDevice, device))
	}
	if len(keys) == 0 {
		return Decision{}
	}
	if wait, paid := c.budget.table.Take(1, keys...); !paid {
		return Decision{Refusal: TooManyNewKeys, Retry: wait}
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

// End frees the connection's places in its network and its site, once the gate has closed it. Ending it again does
// nothing.
func (c *Connection) End() {
	c.lock.Lock()
	ended := c.ended
	c.ended = true
	c.lock.Unlock()
	if !ended {
		c.budget.end(c)
	}
}

// checkFilters is the refusal of a read's filters under limits, if they break one: too many filters, or a filter of
// too many values or with a #g value that isn't a cell.
func checkFilters(limits Limits, filters []nostr.Filter) Decision {
	if limits.FiltersPerRequest > 0 && len(filters) > limits.FiltersPerRequest {
		return Decision{Refusal: TooManyFilters}
	}
	for _, filter := range filters {
		if limits.ValuesPerFilter > 0 && values(filter) > limits.ValuesPerFilter {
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

// values is how many values filter holds in all its lists together: its IDs, its authors, its kinds and every tag's
// values.
func values(filter nostr.Filter) int {
	count := len(filter.IDs) + len(filter.Authors) + len(filter.Kinds)
	for _, tag := range filter.Tags {
		count += len(tag)
	}
	return count
}
