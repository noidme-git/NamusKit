package bloblife_test

import (
	"errors"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/contract"
)

// TestAnOwnersDeleteRemovesThatOwner: of two owners, one's delete removes that owner and keeps the blob, served, for
// the other; the last owner's delete deletes it; and a key that doesn't own it is refused with NotOwner.
func TestAnOwnersDeleteRemovesThatOwner(t *testing.T) {
	life, _ := lifecycle(t, sealedOptions())
	both := upload(t, life, alice, sealed, upload(t, life, bob, sealed, bloblife.Record{}))

	bobs, effects, err := life.Delete(both, alice)
	if err != nil || !slices.Equal(bobs.Owners, []string{bob}) || effects.Removal != "" || !life.Serves(bobs) {
		t.Fatalf("alice's delete: %+v, %+v, %v; want bob the only owner, the blob kept and served", bobs, effects, err)
	}
	if !slices.Equal(both.Owners, sortedKeys(alice, bob)) {
		t.Fatalf("Delete changed the record it was given: %v", both.Owners)
	}
	record, effects, err := life.Delete(bobs, carol)
	if !errors.Is(err, bloblife.NotOwner) || !slices.Equal(record.Owners, bobs.Owners) || effects.Removal != "" {
		t.Fatalf("a key that isn't an owner: %v, %+v, %+v; want %v and nothing changed", err, record, effects,
			bloblife.NotOwner)
	}
	if header := err.Error(); !strings.HasSuffix(header, " [blob.owner]") || strings.Contains(header, carol) {
		t.Fatalf("X-Reason %q; want words and [blob.owner], and never the key", header)
	}
	if _, effects, err := life.Delete(bobs, bob); err != nil || effects.Removal != bloblife.Unowned {
		t.Fatalf("the last owner's delete: %+v, %v; want removal %q", effects, err, bloblife.Unowned)
	}
}

// TestABannedKeysDeleteIsRefused: a key the ban list bans at now is refused everywhere, so its delete is refused with
// BannedKey, of a blob it owns or one it doesn't, which it learns before NotOwner, and the record comes back as it
// was, with no effects; a lifted ban, a ban that lapsed at now, or a ban of another key refuses nothing. Another
// owner's delete goes on as before, whoever the list bans.
func TestABannedKeysDeleteIsRefused(t *testing.T) {
	ban := bans.Entry{Subject: bans.Key, Value: alice, Why: "spam.uploads", Ticket: "T-6", At: start.Add(-time.Hour)}
	lifted := ban
	lifted.Lift, lifted.Why, lifted.At = true, "appeal.upheld", start.Add(-time.Minute)
	lapsed := ban
	lapsed.Until = start
	other := ban
	other.Value = carol
	plain, _ := lifecycle(t, sealedOptions())
	shared := upload(t, plain, alice, sealed, heldBy(t, bob, sealed))
	bobs := heldBy(t, bob, photo)
	tests := []struct {
		name    string
		entries []bans.Entry
		refused bool
	}{
		{"a ban of the key", []bans.Entry{ban}, true},
		{"a ban lifted", []bans.Entry{ban, lifted}, false},
		{"a ban that lapsed at now", []bans.Entry{lapsed}, false},
		{"a ban of another key", []bans.Entry{other}, false},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			options := sealedOptions()
			options.Bans = banList(t, tc.entries...)
			life, _ := lifecycle(t, options)

			record, effects, err := life.Delete(shared, alice)
			switch {
			case !tc.refused && (err != nil || !slices.Equal(record.Owners, []string{bob})):
				t.Fatalf("alice's delete: %v, owners %v; want it taken, bob the only owner", err, record.Owners)
			case tc.refused && !errors.Is(err, bloblife.BannedKey):
				t.Fatalf("alice's delete: %v; want %v", err, bloblife.BannedKey)
			case tc.refused && (!slices.Equal(record.Owners, shared.Owners) || effects != bloblife.Effects{}):
				t.Fatalf("a refused delete: owners %v, %+v; want the record as it was, and no effects",
					record.Owners, effects)
			case tc.refused && (!strings.HasSuffix(err.Error(), " [blob.key.banned]") ||
				strings.Contains(err.Error(), alice)):
				t.Fatalf("X-Reason %q; want words and [blob.key.banned], and never the key", err.Error())
			}

			want := bloblife.NotOwner
			if tc.refused {
				want = bloblife.BannedKey
			}
			if _, _, err := life.Delete(bobs, alice); !errors.Is(err, want) {
				t.Fatalf("alice's delete of a blob she doesn't own: %v; want %v", err, want)
			}
			if record, _, err := life.Delete(shared, bob); err != nil || !slices.Equal(record.Owners, []string{alice}) {
				t.Fatalf("bob's delete: %v, owners %v; want it taken, alice the only owner", err, record.Owners)
			}
		})
	}
}

// TestTheLastOwnersDeleteOfAHeldBlobWaitsForItsTicket: a blob a ticket holds, or one quarantined, stays when its last
// owner deletes it, served to no one, and goes once nothing holds it.
func TestTheLastOwnersDeleteOfAHeldBlobWaitsForItsTicket(t *testing.T) {
	life, _ := lifecycle(t, sealedOptions())
	held, err := life.Hold(upload(t, life, bob, sealed, bloblife.Record{}), "T-9")
	if err != nil {
		t.Fatalf("Hold: %v", err)
	}
	ownerless, effects, err := life.Delete(held, bob)
	if err != nil || effects.Removal != "" || len(ownerless.Owners) != 0 || life.Serves(ownerless) {
		t.Fatalf("the last owner's delete of a held blob: %+v, %+v, %v; want it kept, with no owner, not served",
			ownerless, effects, err)
	}
	if got := life.Retain(ownerless).Removal; got != "" {
		t.Fatalf("a held blob with no owner: removal %q; want it kept", got)
	}
	if got := life.Retain(life.Release(ownerless, "T-9")).Removal; got != bloblife.Unowned {
		t.Fatalf("a blob with no owner, released: removal %q; want %q", got, bloblife.Unowned)
	}

	options := publicOptions(answers(contract.SafetyVerdict{State: contract.SafetyBlocked}))
	life, _ = lifecycle(t, options)
	blocked, _ := check(life, upload(t, life, bob, photo, bloblife.Record{}))
	if _, effects, err := life.Delete(blocked, bob); err != nil || effects.Removal != "" {
		t.Fatalf("the last owner's delete of a blocked blob: %+v, %v; want it kept for its ticket", effects, err)
	}
}

// TestATakedownDeletesAtOnce: a takedown deletes a blob at once, however many own it and whatever holds it.
func TestATakedownDeletesAtOnce(t *testing.T) {
	life, _ := lifecycle(t, publicOptions(answers(contract.SafetyVerdict{State: contract.SafetyFlagged})))
	flagged, _ := check(life, upload(t, life, alice, photo, upload(t, life, bob, photo, bloblife.Record{})))
	held, err := life.Hold(flagged, "T-4")
	if err != nil {
		t.Fatalf("Hold: %v", err)
	}
	if effects := life.Takedown(held); effects.Removal != bloblife.TakenDown {
		t.Fatalf("a takedown of a held blob two keys own: removal %q; want %q", effects.Removal, bloblife.TakenDown)
	}
}

// TestAnOwnerListsTheirBlobs: an owner's list holds the blobs they own, newest first, and no other's.
func TestAnOwnerListsTheirBlobs(t *testing.T) {
	life, clock := lifecycle(t, sealedOptions())
	third := sealed
	third.Hash = strings.Repeat("ef", 32)
	shared := upload(t, life, alice, photo, upload(t, life, bob, photo, bloblife.Record{}))
	clock.Advance(time.Minute)
	bobs := upload(t, life, bob, sealed, bloblife.Record{})
	clock.Advance(time.Minute)
	alices := upload(t, life, alice, third, bloblife.Record{})
	records := slices.Values([]bloblife.Record{bobs, shared, alices})

	tests := []struct {
		name, owner string
		want        []string
	}{
		{"bob", bob, []string{sealed.Hash, photo.Hash}},
		{"alice", alice, []string{third.Hash, photo.Hash}},
		{"carol, who owns none", carol, nil},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			var got []string
			for _, record := range bloblife.List(records, tc.owner) {
				got = append(got, record.Blob.Hash)
			}
			if !slices.Equal(got, tc.want) {
				t.Fatalf("list %v; want %v", got, tc.want)
			}
		})
	}
}

// TestARecordRebuiltInAnotherOrderLosesNothing: a store may rebuild a record with its owners and holds in another
// order than the sorted one a Lifecycle keeps, as from a journal replayed in upload order, and every decision still
// finds each of them: a delete removes the owner, an owner's upload adds no second copy, a hold isn't taken twice, a
// release lets the blob go, and List finds the blob for each owner. A change sorts them again.
func TestARecordRebuiltInAnotherOrderLosesNothing(t *testing.T) {
	life, _ := lifecycle(t, sealedOptions())
	keys := sortedKeys(alice, bob)
	rebuilt := heldBy(t, alice, sealed)
	rebuilt.Owners, rebuilt.Holds = []string{keys[1], keys[0]}, []string{"T-2", "T-1"}

	for _, owner := range keys {
		left, _, err := life.Delete(rebuilt, owner)
		if err != nil || slices.Contains(left.Owners, owner) || len(left.Owners) != 1 {
			t.Fatalf("a delete by %s: %v, owners %v; want one owner left, without it", owner[:8], err, left.Owners)
		}
		if again := upload(t, life, owner, sealed, rebuilt); len(again.Owners) != 2 {
			t.Fatalf("an upload by %s, an owner: owners %v; want the two as they were", owner[:8], again.Owners)
		}
		if owned := bloblife.List(slices.Values([]bloblife.Record{rebuilt}), owner); len(owned) != 1 {
			t.Fatalf("List for %s: %d records; want the blob", owner[:8], len(owned))
		}
	}
	if added := upload(t, life, carol, sealed, rebuilt); !slices.Equal(added.Owners, sortedKeys(alice, bob, carol)) {
		t.Fatalf("an upload by a new owner: owners %v; want all three, sorted", added.Owners)
	}
	if held, err := life.Hold(rebuilt, "T-1"); err != nil || len(held.Holds) != 2 {
		t.Fatalf("a hold by T-1 again: %v, holds %v; want the two as they were", err, held.Holds)
	}
	if held, err := life.Hold(rebuilt, "T-3"); err != nil || !slices.Equal(held.Holds, []string{"T-1", "T-2", "T-3"}) {
		t.Fatalf("a hold by T-3: %v, holds %v; want all three, sorted", err, held.Holds)
	}
	released := life.Release(life.Release(rebuilt, "T-1"), "T-2")
	if released.IsHeld() {
		t.Fatalf("released by both its tickets: holds %v; want none", released.Holds)
	}
}

// TestEachChangeSortsARebuiltRecordsLists: whatever a decision adds to or removes from a record's owners or holds, a
// record a store rebuilt in another order comes back with the list it changed sorted ascending, as Record says.
func TestEachChangeSortsARebuiltRecordsLists(t *testing.T) {
	keys := sortedKeys(alice, bob, carol)
	tests := []struct {
		name   string
		change func(*testing.T, *bloblife.Lifecycle, bloblife.Record) []string
		want   []string
	}{
		{"an owner's delete", func(t *testing.T, life *bloblife.Lifecycle, record bloblife.Record) []string {
			left, _, err := life.Delete(record, keys[1])
			if err != nil {
				t.Fatalf("Delete: %v", err)
			}
			return left.Owners
		}, []string{keys[0], keys[2]}},
		{"an upload by a new owner", func(t *testing.T, life *bloblife.Lifecycle, record bloblife.Record) []string {
			record.Owners = []string{keys[2], keys[0]}
			return upload(t, life, keys[1], sealed, record).Owners
		}, keys},
		{"a ticket's release", func(_ *testing.T, life *bloblife.Lifecycle, record bloblife.Record) []string {
			return life.Release(record, "T-2").Holds
		}, []string{"T-1", "T-3"}},
		{"a new ticket's hold", func(t *testing.T, life *bloblife.Lifecycle, record bloblife.Record) []string {
			record.Holds = []string{"T-3", "T-1"}
			held, err := life.Hold(record, "T-2")
			if err != nil {
				t.Fatalf("Hold: %v", err)
			}
			return held.Holds
		}, []string{"T-1", "T-2", "T-3"}},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			life, _ := lifecycle(t, sealedOptions())
			rebuilt := heldBy(t, alice, sealed)
			rebuilt.Owners, rebuilt.Holds = []string{keys[2], keys[0], keys[1]}, []string{"T-3", "T-1", "T-2"}
			if got := tc.change(t, life, rebuilt); !slices.Equal(got, tc.want) {
				t.Fatalf("the list it changed: %v; want %v", got, tc.want)
			}
		})
	}
}
