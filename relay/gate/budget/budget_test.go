package budget_test

import (
	"net/netip"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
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
// in a neighbouring home of the same site (/48), one in a home at the far end of that site, one in the next site, and
// an IPv4 address.
const (
	home     = "2001:db8:1234:5678::1"
	sameHome = "2001:db8:1234:5678:9abc:def0:1:2"
	nextHome = "2001:db8:1234:5679::1"
	farHome  = "2001:db8:1234:ffff::1"
	nextSite = "2001:db8:1235:5678::1"
	ipv4     = "192.0.2.17"
)

// device is the value a device is known by, as the gate gives it: the keyed hash package bans' DeviceValue gives of
// the ID its attestation names.
func device(t *testing.T, id string) string {
	t.Helper()
	value, err := bans.DeviceValue([]byte("a pepper of thirty-two bytes, no"), id)
	if err != nil {
		t.Fatalf("DeviceValue: %v", err)
	}
	return value
}

// paced reports whether decision refuses with refusal and a retry of want, or the nanoseconds more a rate's rounding
// adds: a rate a float doesn't hold exactly waits a little longer, never less.
func paced(decision budget.Decision, refusal budget.Refusal, want time.Duration) bool {
	return decision.Refusal == refusal && decision.Retry >= want && decision.Retry-want < time.Microsecond
}
