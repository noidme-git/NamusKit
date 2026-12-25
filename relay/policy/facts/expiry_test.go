package facts_test

import (
	"bytes"
	"encoding/base64"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strconv"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/facts"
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

// expiring is sender's listing at d, made minutes after start, which lapses at expires (NIP-40).
func expiring(sender policytest.Sender, d string, minutes int, expires time.Time) policy.Input {
	event := listing(d, minutes)
	event.Tags = append(event.Tags, []string{"expiration", strconv.FormatInt(expires.Unix(), 10)})
	return sender.Input(event, start.Add(time.Duration(minutes)*time.Minute))
}

func TestAHeldEventLapsesAtItsExpiry(t *testing.T) {
	clock := testkit.NewManualClock(start)
	o := options(t.TempDir(), clock)
	o.Bound = 4
	store := open(t, o)
	fake := &policytest.Facts{Now: clock.Now}
	expires := start.Add(24 * time.Hour)
	bike := expiring(bob, "bike", 1, expires)
	lamp := expiring(alice, "lamp", 1, expires)
	held := carol.Input(desk, start.Add(time.Minute))
	for _, w := range []policy.FactsWriter{store, fake} {
		for _, in := range []policy.Input{bike, lamp, held} {
			w.Hold(in, heldReasons)
		}
	}
	if _, err := store.Approve(lamp.Event.ID); err != nil {
		t.Fatalf("Approve: %v", err)
	}
	marked := fake.Holds[lamp.Event.ID]
	marked.Approved = true
	fake.Holds[lamp.Event.ID] = marked
	lampAt, _ := lamp.Event.Address()
	bikeAt, _ := bike.Event.Address()
	answer := func(f policy.Facts) string {
		_, bikeHeld := f.Held(bike.Event.ID)
		_, deskHeld := f.Held(held.Event.ID)
		return fmt.Sprintf("bike held %v, desk held %v, lamp approved %v, held at the bike's %v and the lamp's %v",
			bikeHeld, deskHeld, f.Approved(lamp.Event.ID), f.HeldAt(bikeAt), f.HeldAt(lampAt))
	}
	tests := []struct {
		name string
		at   time.Time
		want string
	}{
		{"a nanosecond before the expiry", expires.Add(-time.Nanosecond),
			"bike held true, desk held true, lamp approved true, held at the bike's true and the lamp's true"},
		// The relay wouldn't serve the approved lamp from its expiry on, so its import would bring nothing.
		{"at the expiry", expires,
			"bike held false, desk held true, lamp approved false, held at the bike's false and the lamp's false"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			clock.Advance(test.at.Sub(clock.Now()))
			if got := answer(store); got != test.want {
				t.Errorf("the store answers %s, want %s", got, test.want)
			}
			if got := answer(fake); got != test.want {
				t.Errorf("the contract's fake answers %s, want %s", got, test.want)
			}
		})
	}
	if _, err := store.Approve(bike.Event.ID); !errors.Is(err, facts.ErrNotHeld) {
		t.Errorf("Approve of a lapsed event: %v, want ErrNotHeld", err)
	}
	if _, err := store.Reject(lamp.Event.ID); !errors.Is(err, facts.ErrNotHeld) {
		t.Errorf("Reject of a lapsed approved event: %v, want ErrNotHeld", err)
	}

	// A lapsed version holds no place among its address's versions: an older one, made to last longer, is held.
	older := expiring(bob, "bike", 0, expires.Add(24*time.Hour))
	for _, w := range []policy.FactsWriter{store, fake} {
		w.Hold(older, heldReasons)
	}
	if _, isHeld := store.Held(older.Event.ID); !isHeld {
		t.Error("a version older than a lapsed one isn't held")
	}
	if _, isHeld := fake.Held(older.Event.ID); !isHeld {
		t.Error("the contract's fake doesn't hold a version older than a lapsed one")
	}

	// The journal is compacted as the writes go on, and keeps no lapsed event's bytes.
	for hour := range 20 {
		store.SetAddress(addressOf(carol, "desk"), policy.AddressFacts{Category: "homes",
			Expires: expires.Add(time.Duration(hour) * time.Hour)})
	}
	data, err := os.ReadFile(filepath.Join(o.Dir, facts.JournalName))
	if err != nil {
		t.Fatal(err)
	}
	for name, in := range map[string]policy.Input{"bike": bike, "lamp": lamp} {
		if bytes.Contains(data, []byte(base64.StdEncoding.EncodeToString(in.Raw))) {
			t.Errorf("the compacted journal keeps the lapsed %s's bytes", name)
		}
	}
	for name, in := range map[string]policy.Input{"desk": held, "older bike": older} {
		if !bytes.Contains(data, []byte(base64.StdEncoding.EncodeToString(in.Raw))) {
			t.Errorf("the compacted journal lost the held %s's bytes", name)
		}
	}
	if err := store.Close(); err != nil {
		t.Fatalf("Close: %v", err)
	}
	store = open(t, o)
	// The older bike is held at the bike's address now, and the lapsed lamp is gone.
	want := "bike held false, desk held true, lamp approved false, held at the bike's true and the lamp's false"
	if got := answer(store); got != want {
		t.Errorf("after a restart the store answers %s, want %s", got, want)
	}
}
