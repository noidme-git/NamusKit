package bloblife_test

import (
	"context"
	"errors"
	"reflect"
	"testing"

	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/contract"
)

// TestADecisionOnNoBlobChangesNothing: the zero Record is no blob, as the server holds for a hash it holds nothing
// of, as when moderation runs a step again after the blob went. No decision on it but Upload makes a record or asks
// for an effect: a takedown deletes and purges nothing, a quarantine keeps nothing, a retention check past every
// clock deletes nothing, and no classifier is asked; a delete and a moderator's decision are refused as before. It
// has no URLs.
func TestADecisionOnNoBlobChangesNothing(t *testing.T) {
	none := bloblife.Record{}
	tests := []struct {
		name   string
		decide func(*bloblife.Lifecycle) (bloblife.Record, bloblife.Effects, error)
		err    error
	}{
		{"a takedown", func(life *bloblife.Lifecycle) (bloblife.Record, bloblife.Effects, error) {
			return none, life.Takedown(none), nil
		}, nil},
		{"a quarantine", func(life *bloblife.Lifecycle) (bloblife.Record, bloblife.Effects, error) {
			record, effects := life.Quarantine(none)
			return record, effects, nil
		}, nil},
		{"a retention check past every clock", func(life *bloblife.Lifecycle) (bloblife.Record, bloblife.Effects,
			error) {
			return none, life.Retain(none), nil
		}, nil},
		{"a reference", func(life *bloblife.Lifecycle) (bloblife.Record, bloblife.Effects, error) {
			return life.Reference(none), bloblife.Effects{}, nil
		}, nil},
		{"a hold", func(life *bloblife.Lifecycle) (bloblife.Record, bloblife.Effects, error) {
			record, err := life.Hold(none, "T-1")
			return record, bloblife.Effects{}, err
		}, nil},
		{"a release", func(life *bloblife.Lifecycle) (bloblife.Record, bloblife.Effects, error) {
			return life.Release(none, "T-1"), bloblife.Effects{}, nil
		}, nil},
		{"a safety check", func(life *bloblife.Lifecycle) (bloblife.Record, bloblife.Effects, error) {
			if life.Due(none) {
				return none, bloblife.Effects{}, errors.New("due for a check")
			}
			record, effects := life.Apply(none, life.Check(context.Background(), none))
			return record, effects, nil
		}, nil},
		{"a delete", func(life *bloblife.Lifecycle) (bloblife.Record, bloblife.Effects, error) {
			return life.Delete(none, bob)
		}, bloblife.NotOwner},
		{"a moderator's decision", func(life *bloblife.Lifecycle) (bloblife.Record, bloblife.Effects, error) {
			record, err := life.Decide(none, contract.SafetyClean)
			return record, bloblife.Effects{}, err
		}, bloblife.ErrDecision},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			classifier := answers(contract.SafetyVerdict{State: contract.SafetyBlocked})
			options := publicOptions(classifier)
			options.Policy.OrphanAfter, options.Policy.UnusedAfter, options.Policy.Lifetime = 2*day, 30*day, 2*day
			life, clock := lifecycle(t, options)
			clock.Advance(3650 * day)
			record, effects, err := tc.decide(life)
			if !errors.Is(err, tc.err) {
				t.Fatalf("error %v; want %v", err, tc.err)
			}
			if !reflect.DeepEqual(record, none) || effects != (bloblife.Effects{}) {
				t.Fatalf("%+v, %+v; want no blob and no effects", record, effects)
			}
			if checked := classifier.Checked(); len(checked) != 0 {
				t.Fatalf("the classifier was asked about %v; want nothing", checked)
			}
		})
	}
	if urls := none.URLs("https://blobs.example"); urls != nil {
		t.Fatalf("no blob's URLs %q; want none", urls)
	}
}
