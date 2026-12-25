package budget

import (
	"fmt"
	"net/netip"
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/ratelimit"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// Budget keeps what each network, site, connection, login and device has spent of a relay's Limits. Several
// goroutines may use it at once.
type Budget struct {
	limits Limits
	keyer  ratelimit.Keyer
	table  *ratelimit.Table
	lock   sync.Mutex
	// connections counts the open connections of each network and site whose connections the budget counts, by its
	// keyed hash, while it has one: a network's hash and a site's differ, even for an IPv4 address, which is both.
	connections map[string]int
}

// New makes a budget of limits on the clock now, whose buckets keyer names, so they hold no address, public key or
// device in clear. It refuses with ErrLimits limits it can't keep, with every refusal Check gives them.
func New(limits Limits, keyer ratelimit.Keyer, now func() time.Time) (*Budget, error) {
	var refusals strict.Collector
	limits.Check(&refusals, "$")
	if err := refusals.Err(); err != nil {
		return nil, fmt.Errorf("%w: %w", ErrLimits, err)
	}
	table, err := ratelimit.NewTable(ratelimit.Config{Limits: limits.buckets()}, now)
	if err != nil {
		return nil, err
	}
	return &Budget{limits: limits, keyer: keyer, table: table, connections: map[string]int{}}, nil
}

// Open opens a connection from address, which counts in its network and its site, as package ratelimit's Networks
// gives them: an IPv6 address's /64 and /48, or an IPv4 address, both; every address that isn't valid counts in one
// network and one site, the strict reading. It refuses one more than ConnectionsPerNetwork from a network, or than
// ConnectionsPerSite from a site, giving no connection and taking no place in either. A connection the budget opens is
// ended with End, once the gate closes it, or its places stay taken.
func (b *Budget) Open(address netip.Addr) (*Connection, Decision) {
	home, site := ratelimit.Networks(address)
	connection := &Connection{budget: b,
		network: b.keyer.Key("", ratelimit.ScopeNetwork64, home.String()).ID,
		site:    b.keyer.Key("", ratelimit.ScopeNetwork48, site.String()).ID}
	places := b.places(connection)
	b.lock.Lock()
	defer b.lock.Unlock()
	for _, place := range places {
		if b.connections[place.id] >= place.most {
			return nil, Decision{Refusal: TooManyConnections}
		}
	}
	for _, place := range places {
		b.connections[place.id]++
	}
	if b.limits.SubscriptionsPerConnection > 0 {
		connection.subscriptions = map[string]bool{}
	}
	return connection, Decision{}
}

// place is a network or a site whose open connections the budget counts: its keyed hash, and the most it holds.
type place struct {
	id   string
	most int
}

// places are the places of connection whose connections the budget counts: its network, under ConnectionsPerNetwork,
// and its site, under ConnectionsPerSite, for those that are on.
func (b *Budget) places(connection *Connection) []place {
	var places []place
	if most := b.limits.ConnectionsPerNetwork; most > 0 {
		places = append(places, place{connection.network, most})
	}
	if most := b.limits.ConnectionsPerSite; most > 0 {
		places = append(places, place{connection.site, most})
	}
	return places
}

// end frees the places connection held, in the networks and sites whose connections the budget counts.
func (b *Budget) end(connection *Connection) {
	places := b.places(connection)
	if len(places) == 0 {
		return
	}
	b.lock.Lock()
	defer b.lock.Unlock()
	for _, place := range places {
		if b.connections[place.id]--; b.connections[place.id] <= 0 {
			delete(b.connections, place.id)
		}
	}
}

// writeKeys are the buckets a write in class pays from: one for each of logins, under the class's PerLogin, and one
// for device, under its PerDevice, for those that are on.
func (b *Budget) writeKeys(class writeClass, logins []string, device string) []ratelimit.Key {
	var keys []ratelimit.Key
	if class.limit.PerLogin.on() {
		for _, login := range logins {
			keys = append(keys, b.keyer.Key(class.class, ratelimit.ScopePublicKey, login))
		}
	}
	if class.limit.PerDevice.on() && device != "" {
		keys = append(keys, b.keyer.Key(class.class, scopeDevice, device))
	}
	return keys
}

// spent reports whether key's bucket holds less than one token now: the bucket that refused a take of one.
func (b *Budget) spent(key ratelimit.Key) bool {
	return b.table.Level(key) < 1
}
