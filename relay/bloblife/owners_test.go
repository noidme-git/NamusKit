package bloblife_test

import (
	"errors"
	"slices"
	"strings"
	"testing"
	"time"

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
	blocked, _ := check(t, life, upload(t, life, bob, photo, bloblife.Record{}))
	if _, effects, err := life.Delete(blocked, bob); err != nil || effects.Removal != "" {
		t.Fatalf("the last owner's delete of a blocked blob: %+v, %v; want it kept for its ticket", effects, err)
	}
}

// TestATakedownDeletesAtOnce: a takedown deletes a blob at once, however many own it and whatever holds it.
func TestATakedownDeletesAtOnce(t *testing.T) {
	life, _ := lifecycle(t, publicOptions(answers(contract.SafetyVerdict{State: contract.SafetyFlagged})))
	flagged, _ := check(t, life, upload(t, life, alice, photo, upload(t, life, bob, photo, bloblife.Record{})))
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
