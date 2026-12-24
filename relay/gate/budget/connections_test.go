package budget_test

import (
	"net/netip"
	"testing"

	"github.com/noidme-git/NamusKit/relay/gate/budget"
)

// A network holds at most ConnectionsPerNetwork connections at once: an IPv6 /64, whatever its addresses, or one IPv4
// address. Another network has its own, a connection that ends frees its place once, however often it ends, and with
// no number, a network holds any.
func TestConnectionsPerNetwork(t *testing.T) {
	refused := budget.Decision{Refusal: budget.TooManyConnections}
	b, _ := newBudget(t, budget.Limits{ConnectionsPerNetwork: 3})
	first := open(t, b, home)
	open(t, b, sameHome)
	open(t, b, "2001:db8:1234:5678::ffff")
	for _, address := range []string{home, sameHome, "2001:db8:1234:5678:1::7"} {
		if connection, got := b.Open(netip.MustParseAddr(address)); got != refused || connection != nil {
			t.Errorf("a fourth connection from the /64, from %s: Open = %v, %+v; want %+v", address, connection, got,
				refused)
		}
	}
	open(t, b, nextHome)
	for range 3 {
		open(t, b, ipv4)
	}
	if _, got := b.Open(netip.MustParseAddr("::ffff:" + ipv4)); got != refused {
		t.Errorf("a fourth from the IPv4 address, mapped into IPv6: Open = %+v, want %+v", got, refused)
	}
	open(t, b, "192.0.2.18")

	first.End()
	first.End()
	open(t, b, sameHome)
	if _, got := b.Open(netip.MustParseAddr(home)); got != refused {
		t.Errorf("a connection that ended twice freed two places: Open = %+v, want %+v", got, refused)
	}

	t.Run("addresses that aren't valid", func(t *testing.T) {
		b, _ := newBudget(t, budget.Limits{ConnectionsPerNetwork: 2})
		for range 2 {
			if connection, got := b.Open(netip.Addr{}); got != (budget.Decision{}) || connection == nil {
				t.Fatalf("Open = %v, %+v; want a connection", connection, got)
			}
		}
		if _, got := b.Open(netip.Addr{}); got != refused {
			t.Errorf("a third with no valid address: Open = %+v, want %+v: they share one network", got, refused)
		}
	})

	t.Run("no number", func(t *testing.T) {
		b, _ := newBudget(t, budget.Limits{})
		for range 100 {
			open(t, b, home)
		}
	})
}
