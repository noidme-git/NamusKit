package facts_test

import (
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

func TestAListingFreesItsSlotAtItsExpiry(t *testing.T) {
	clock := testkit.NewManualClock(start)
	o := options(t.TempDir(), clock)
	store := open(t, o)
	fake := &policytest.Facts{Now: clock.Now}
	expires := start.Add(30 * 24 * time.Hour)
	for _, w := range []policy.FactsWriter{store, fake} {
		w.SetAddress(addressOf(alice, "phone"), policy.AddressFacts{Category: "phones", Published: start,
			Expires: expires})
		w.SetAddress(addressOf(alice, "case"), policy.AddressFacts{Category: "phones", Published: start,
			Expires: expires.Add(time.Hour)})
		w.SetAddress(addressOf(alice, "sold"), policy.AddressFacts{Category: "phones", Published: start,
			Expires: expires, Freed: true})
		w.SetAddress(addressOf(alice, "charger"), policy.AddressFacts{Category: "phones", Published: start})
	}
	tests := []struct {
		name string
		at   time.Time
		want int
	}{
		{"before any lapses", start, 3},
		{"a nanosecond before the first lapses", expires.Add(-time.Nanosecond), 3},
		{"at the first's expiry", expires, 2},
		{"at the second's", expires.Add(time.Hour), 1},
		{"a year on, the one that never lapses", expires.Add(365 * 24 * time.Hour), 1},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			clock.Advance(test.at.Sub(clock.Now()))
			if got := store.Live(alice.Signer.PublicKey(), "phones"); got != test.want {
				t.Errorf("%d live, want %d", got, test.want)
			}
			if got := fake.Live(alice.Signer.PublicKey(), "phones"); got != test.want {
				t.Errorf("the contract's fake counts %d live, want %d", got, test.want)
			}
		})
	}
	if kept, found := store.Address(addressOf(alice, "phone")); !found || !kept.Expires.Equal(expires) {
		t.Errorf("a lapsed listing's address keeps %+v (%v), want its facts kept, its slot freed", kept, found)
	}
	if err := store.Close(); err != nil {
		t.Fatalf("Close: %v", err)
	}
	if got := open(t, o).Live(alice.Signer.PublicKey(), "phones"); got != 1 {
		t.Errorf("after a restart, %d live, want 1", got)
	}
}
