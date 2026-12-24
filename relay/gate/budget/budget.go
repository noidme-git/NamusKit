package budget

import (
	"net/netip"
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/ratelimit"
)

// Budget keeps what each network, connection, login and device has spent of a relay's Limits. Several goroutines may
// use it at once.
type Budget struct {
	limits Limits
	keyer  ratelimit.Keyer
	table  *ratelimit.Table
	lock   sync.Mutex
	// connections counts each network's open connections, by its keyed hash, while it has one.
	connections map[string]int
}

// New makes a budget of limits on the clock now, whose buckets keyer names, so they hold no address, public key or
// device in clear. It refuses with ErrLimits limits it can't keep: a number below zero, and a rate with a count below
// zero, or above zero with no time to refill it over.
func New(limits Limits, keyer ratelimit.Keyer, now func() time.Time) (*Budget, error) {
	if err := limits.check(); err != nil {
		return nil, err
	}
	table, err := ratelimit.NewTable(ratelimit.Config{Limits: limits.buckets()}, now)
	if err != nil {
		return nil, err
	}
	return &Budget{limits: limits, keyer: keyer, table: table, connections: map[string]int{}}, nil
}

// Open opens a connection from address, which counts in its home network, as package ratelimit's Networks gives it:
// an IPv6 address's /64, or an IPv4 address; every address that isn't valid counts in one network, the strict
// reading. It refuses one more than ConnectionsPerNetwork from a network, giving no connection. A connection the
// budget opens is ended with End, once the gate closes it, or its place stays taken.
func (b *Budget) Open(address netip.Addr) (*Connection, Decision) {
	home, _ := ratelimit.Networks(address)
	network := b.keyer.Key("", ratelimit.ScopeNetwork64, home.String()).ID
	b.lock.Lock()
	defer b.lock.Unlock()
	if most := b.limits.ConnectionsPerNetwork; most > 0 {
		if b.connections[network] >= most {
			return nil, Decision{Refusal: TooManyConnections}
		}
		b.connections[network]++
	}
	connection := &Connection{budget: b, network: network}
	if b.limits.SubscriptionsPerConnection > 0 {
		connection.subscriptions = map[string]bool{}
	}
	return connection, Decision{}
}

// end frees the place a connection from network held, when the budget counts them.
func (b *Budget) end(network string) {
	if b.limits.ConnectionsPerNetwork == 0 {
		return
	}
	b.lock.Lock()
	defer b.lock.Unlock()
	if b.connections[network]--; b.connections[network] <= 0 {
		delete(b.connections, network)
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
