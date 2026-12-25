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

// A site holds at most ConnectionsPerSite connections at once, from all its networks together: an IPv6 /48, whose
// 65,536 networks would each hold ConnectionsPerNetwork, or an IPv4 address, its own site. Another site has its own,
// a connection its network refuses takes no place in its site, one that ends frees its place in both, and with no
// number, a site holds any.
func TestConnectionsPerSite(t *testing.T) {
	refused := budget.Decision{Refusal: budget.TooManyConnections}
	b, _ := newBudget(t, budget.Limits{ConnectionsPerNetwork: 2, ConnectionsPerSite: 3})
	first := open(t, b, home)
	open(t, b, sameHome)
	if _, got := b.Open(netip.MustParseAddr(home)); got != refused {
		t.Errorf("a third from the network: Open = %+v, want %+v", got, refused)
	}
	open(t, b, nextHome)
	for _, address := range []string{nextHome, farHome} {
		if connection, got := b.Open(netip.MustParseAddr(address)); got != refused || connection != nil {
			t.Errorf("a fourth from the site, from %s: Open = %v, %+v; want %+v", address, connection, got, refused)
		}
	}
	open(t, b, nextSite)

	first.End()
	open(t, b, farHome)
	if _, got := b.Open(netip.MustParseAddr(home)); got != refused {
		t.Errorf("a fourth from the site once one ended and another opened: Open = %+v, want %+v", got, refused)
	}

	t.Run("an IPv4 address, its own site", func(t *testing.T) {
		b, _ := newBudget(t, budget.Limits{ConnectionsPerSite: 2})
		open(t, b, ipv4)
		open(t, b, "::ffff:"+ipv4)
		if _, got := b.Open(netip.MustParseAddr(ipv4)); got != refused {
			t.Errorf("a third from the address: Open = %+v, want %+v", got, refused)
		}
		open(t, b, "192.0.2.18")
	})

	t.Run("no number", func(t *testing.T) {
		b, _ := newBudget(t, budget.Limits{ConnectionsPerNetwork: 1})
		for _, address := range []string{home, nextHome, farHome, "2001:db8:1234:1::1"} {
			open(t, b, address)
		}
	})
}
