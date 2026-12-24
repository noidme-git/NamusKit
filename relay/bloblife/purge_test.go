package bloblife_test

import (
	"context"
	"errors"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/contract/contracttest"
)

// TestEachDecisionThatStopsServingABlobPurgesIt: every decision after which the server no longer serves a blob it
// may have served, a deletion or a quarantine, asks the server to drop the copies a cache keeps of it; a decision
// that keeps serving it, or never served it, asks for none.
func TestEachDecisionThatStopsServingABlobPurgesIt(t *testing.T) {
	verdict := func(state contract.SafetyState) func(*testing.T) bloblife.Effects {
		return func(t *testing.T) bloblife.Effects {
			life, _ := lifecycle(t, publicOptions(answers(contract.SafetyVerdict{State: state})))
			_, effects := check(t, life, upload(t, life, bob, photo, bloblife.Record{}))
			return effects
		}
	}
	retained := func(options bloblife.Options, named bool) func(*testing.T) bloblife.Effects {
		return func(t *testing.T) bloblife.Effects {
			life, clock := lifecycle(t, options)
			record := upload(t, life, bob, sealed, bloblife.Record{})
			if named {
				record = life.Reference(record)
			}
			clock.Advance(2 * day)
			return life.Retain(record)
		}
	}
	deleted := func(owners []string, hold bool, after time.Duration) func(*testing.T) bloblife.Effects {
		return func(t *testing.T) bloblife.Effects {
			life, clock := lifecycle(t, retaining(0, 0, 2*day))
			record := bloblife.Record{}
			for _, owner := range owners {
				record = upload(t, life, owner, sealed, record)
			}
			if hold {
				record, _ = life.Hold(record, "T-1")
			}
			clock.Advance(after)
			_, effects, err := life.Delete(record, bob)
			if err != nil {
				t.Fatalf("Delete: %v", err)
			}
			return effects
		}
	}
	tests := []struct {
		name    string
		effects func(*testing.T) bloblife.Effects
		purges  bool
	}{
		{"a flag", verdict(contract.SafetyFlagged), true},
		{"a block", verdict(contract.SafetyBlocked), true},
		{"a clean verdict", verdict(contract.SafetyClean), false},
		{"no verdict", func(t *testing.T) bloblife.Effects {
			down := &contracttest.Classifier{Answer: func(contract.BlobRef) (contract.SafetyVerdict, error) {
				return contract.SafetyVerdict{}, errors.New("the service is down")
			}}
			life, _ := lifecycle(t, publicOptions(down))
			_, effects, _ := life.Check(context.Background(), upload(t, life, bob, photo, bloblife.Record{}))
			return effects
		}, false},
		{"an orphan", retained(retaining(2*day, 0, 0), false), true},
		{"a blob unused", retained(retaining(0, 2*day, 0), true), true},
		{"a blob past its lifetime", retained(retaining(0, 0, 2*day), true), true},
		{"a blob kept", retained(retaining(2*day, 3*day, 3*day), true), false},
		{"a delete with an owner left", deleted([]string{alice, bob}, false, 0), false},
		{"a delete with an owner left, past its lifetime", deleted([]string{alice, bob}, false, 2*day), true},
		{"the last owner's delete", deleted([]string{bob}, false, 0), true},
		{"the last owner's delete of a held blob", deleted([]string{bob}, true, 0), true},
		{"a takedown", func(t *testing.T) bloblife.Effects {
			life, _ := lifecycle(t, sealedOptions())
			return life.Takedown(upload(t, life, bob, sealed, bloblife.Record{}))
		}, true},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			if effects := tc.effects(t); effects.Purge != tc.purges {
				t.Fatalf("effects %+v; want Purge %v", effects, tc.purges)
			}
		})
	}
}

// TestARecordsURLsAreEveryOneACacheKeeps: a blob's URLs are, at each of its namespace's origins, its hash, and for a
// type a client opens by its name, its hash and extension too, the descriptor's URL among them; the URLs a purge
// drops.
func TestARecordsURLsAreEveryOneACacheKeeps(t *testing.T) {
	origins := []string{"https://blobs.example", "https://images.example/"}
	photos := heldBy(t, alice, photo)
	want := []string{
		"https://blobs.example/" + photo.Hash, "https://blobs.example/" + photo.Hash + ".jpg",
		"https://images.example/" + photo.Hash, "https://images.example/" + photo.Hash + ".jpg",
	}
	if got := photos.URLs(origins...); !slices.Equal(got, want) {
		t.Fatalf("a photo's URLs %q; want %q", got, want)
	}
	if url := photos.Descriptor(origins[0]).URL; !slices.Contains(photos.URLs(origins...), url) {
		t.Fatalf("the descriptor's URL %q isn't among the URLs", url)
	}
	want = []string{"https://blobs.example/" + sealed.Hash, "https://images.example/" + sealed.Hash}
	if got := heldBy(t, alice, sealed).URLs(origins...); !slices.Equal(got, want) {
		t.Fatalf("sealed bytes' URLs %q; want %q", got, want)
	}
	if got := photos.URLs(); got != nil {
		t.Fatalf("URLs at no origin %q; want none", got)
	}
}
