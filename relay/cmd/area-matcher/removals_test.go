package main

import (
	"context"
	"os"
	"path/filepath"
	"strconv"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/control"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
)

// deletionBy is a request signer makes at createdAt to delete what tags name (NIP-09).
func deletionBy(t *testing.T, signer nostrtest.Signer, createdAt time.Duration, tags ...[]string) nostr.Event {
	t.Helper()
	event, err := signer.Sign(context.Background(), nostr.Event{CreatedAt: testStart + int64(createdAt/time.Second),
		Kind: 5, Tags: tags})
	if err != nil {
		t.Fatal(err)
	}
	return event
}

// lampAddress is the text of the address of bob's listing under d.
func lampAddress(d string) string {
	return nostr.Address{Kind: 30402, PubKey: bob().PublicKey(), Identifier: d}.String()
}

// TestADeletedListingNeverAlerts: a listing its author deletes while its alert waits is dropped from the alert, by
// its address or its version's ID; a version of it the deletion removes that comes later, as a backfill gives them,
// is kept out and counted; and a version made after the deletion counts again. An alert whose every listing is
// deleted isn't sent.
func TestADeletedListingNeverAlerts(t *testing.T) {
	f := newAlertFixture(t, time.Unix(testStart, 0).Add(-time.Hour))
	f.read(t, lamp(t, "lamp-1", 0))
	f.expectAlerts(t, "the first listing", "lamps:1")
	f.at(time.Minute)
	byID := lamp(t, "lamp-2", time.Minute)
	f.read(t, byID, lamp(t, "lamp-3", time.Minute))
	f.at(2 * time.Minute)
	f.read(t, deletionBy(t, bob(), 2*time.Minute, []string{"e", byID.ID}),
		deletionBy(t, bob(), 2*time.Minute, []string{"a", lampAddress("lamp-3")}, []string{"k", "30402"}))
	f.at(quiet)
	f.alerter.due(f.clock.Now())
	f.expectAlerts(t, "at the quiet period's end, both listings deleted")

	f.at(quiet + time.Minute)
	f.read(t, listingAt(t, bob(), "lamp-3", testStart+90, "tdr1v", "lamps"), byID)
	f.at(2 * quiet)
	f.alerter.due(f.clock.Now())
	f.expectAlerts(t, "versions the deletions removed, come late")
	if counted := f.counts(); counted[countRemoved] != 2 || counted[countDeletions] != 2 {
		t.Errorf("counted %v, want 2 deletions read and 2 listings kept out", counted)
	}
	f.read(t, lamp(t, "lamp-3", 2*quiet))
	f.expectAlerts(t, "a version made after the deletion", "lamps:1")
}

// TestAnotherKeysDeletionChangesNothing: a request by another key to delete a seller's listing, by its version's ID
// or by its address, removes nothing, so no key can keep another's listing out of the alerts.
func TestAnotherKeysDeletionChangesNothing(t *testing.T) {
	f := newAlertFixture(t, time.Unix(testStart, 0).Add(-time.Hour))
	f.read(t, lamp(t, "lamp-1", 0))
	f.expectAlerts(t, "the first listing", "lamps:1")
	f.at(time.Minute)
	pending := lamp(t, "lamp-2", time.Minute)
	f.read(t, pending)
	f.read(t, deletionBy(t, carol(), 2*time.Minute, []string{"e", pending.ID}, []string{"a", lampAddress("lamp-2")}))
	f.at(quiet)
	f.alerter.due(f.clock.Now())
	f.expectAlerts(t, "at the quiet period's end", "lamps:1")
	f.at(quiet + time.Minute)
	f.read(t, lamp(t, "lamp-2", quiet+time.Minute))
	if counted := f.counts(); counted[countRemoved] != 0 {
		t.Errorf("counted %v, want no listing kept out", counted)
	}
}

// TestAnExpiredListingNeverAlerts: a listing that ends, as its expiration says, while its alert waits is dropped from
// the alert.
func TestAnExpiredListingNeverAlerts(t *testing.T) {
	f := newAlertFixture(t, time.Unix(testStart, 0).Add(-time.Hour))
	f.read(t, lamp(t, "lamp-1", 0))
	f.expectAlerts(t, "the first listing", "lamps:1")
	f.at(time.Minute)
	f.read(t, listingAt(t, bob(), "lamp-2", testStart+60, "tdr1v", "lamps",
		[]string{"expiration", strconv.Itoa(testStart + 300)}))
	f.at(quiet)
	f.alerter.due(f.clock.Now())
	f.expectAlerts(t, "at the quiet period's end, the listing ended")
}

// TestAnEvictionThroughTheControlSocketDropsWhatItNames: the relay's moderation evicts through the matcher's control
// socket: what an eviction names is dropped from the alerts waiting, whoever made it, and every version of it that
// comes later is kept out, for good. An eviction the socket refuses changes nothing.
func TestAnEvictionThroughTheControlSocketDropsWhatItNames(t *testing.T) {
	f := newAlertFixture(t, time.Unix(testStart, 0).Add(-time.Hour))
	dir, err := os.MkdirTemp("", "control")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = os.RemoveAll(dir) })
	socket := filepath.Join(dir, "area-matcher.sock")
	server, err := control.Listen(socket, control.Mux{Evicter: f.removals}, control.Options{})
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	served := make(chan error, 1)
	go func() { served <- server.Serve(ctx) }()
	defer func() {
		cancel()
		<-served
	}()
	moderation := control.NewClient(socket)

	f.read(t, lamp(t, "lamp-1", 0))
	f.expectAlerts(t, "the first listing", "lamps:1")
	f.at(time.Minute)
	f.read(t, lamp(t, "lamp-2", time.Minute), listingAt(t, carol(), "lamp-9", testStart+60, "tdr1v", "lamps"))
	if err := moderation.Evict(ctx, contract.Eviction{Keys: []string{"carol"}}); err == nil {
		t.Error("an eviction that names no key's shape is taken")
	}
	if err := moderation.Evict(ctx, contract.Eviction{Addresses: []string{lampAddress("lamp-2")},
		Keys: []string{carol().PublicKey()}}); err != nil {
		t.Fatalf("the eviction is refused: %v", err)
	}
	f.at(quiet)
	f.alerter.due(f.clock.Now())
	f.expectAlerts(t, "at the quiet period's end, both listings evicted")

	f.at(quiet + time.Minute)
	f.read(t, lamp(t, "lamp-2", quiet+time.Minute),
		listingAt(t, carol(), "lamp-10", testStart+int64((quiet+time.Minute)/time.Second), "tdr1v", "lamps"))
	f.at(2 * quiet)
	f.alerter.due(f.clock.Now())
	f.expectAlerts(t, "later versions of what was evicted")
	if counted := f.counts(); counted[countEvictions] != 1 || counted[countRemoved] != 2 {
		t.Errorf("counted %v, want 1 eviction and 2 listings kept out", counted)
	}
}
