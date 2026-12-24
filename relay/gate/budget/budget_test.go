package budget_test

import (
	"net/netip"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/gate/budget"
	"github.com/noidme-git/NamusKit/relay/ratelimit"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// start is the time the tests' clocks start at.
func start() time.Time {
	return time.Date(2026, 12, 24, 9, 0, 0, 0, time.UTC)
}

// newBudget makes a budget on a manual clock, failing the test when the limits are refused.
func newBudget(t *testing.T, limits budget.Limits) (*budget.Budget, *testkit.ManualClock) {
	t.Helper()
	keyer, err := ratelimit.NewKeyer(testkit.Random("budget"))
	if err != nil {
		t.Fatalf("NewKeyer: %v", err)
	}
	clock := testkit.NewManualClock(start())
	b, err := budget.New(limits, keyer, clock.Now)
	if err != nil {
		t.Fatalf("New: %v", err)
	}
	return b, clock
}

// open opens a connection from address, failing the test when the budget refuses it.
func open(t *testing.T, b *budget.Budget, address string) *budget.Connection {
	t.Helper()
	connection, decision := b.Open(netip.MustParseAddr(address))
	if decision != (budget.Decision{}) || connection == nil {
		t.Fatalf("Open(%s) = %v, %+v; want a connection", address, connection, decision)
	}
	return connection
}

// The addresses the tests connect from, from the ranges kept for documentation: two in one home network (/64), one
// in a neighbouring home of the same site, and an IPv4 address.
const (
	home     = "2001:db8:1234:5678::1"
	sameHome = "2001:db8:1234:5678:9abc:def0:1:2"
	nextHome = "2001:db8:1234:5679::1"
	ipv4     = "192.0.2.17"
)
