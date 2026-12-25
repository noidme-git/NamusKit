package plans_test

import (
	"errors"
	"reflect"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/plans"
)

// TestAStepsFiltersSelectWhatItNames: a step's filters select from a relay's store what it names, a filter each:
// its events by ID; each address's every version, by its d tag for an addressable kind; every event by its keys; and
// every gift wrap tagged to its WrapsTo keys; those by and to a key dated at or before its until, when it gives one.
func TestAStepsFiltersSelectWhatItNames(t *testing.T) {
	until := time.Unix(1_800_000_000, 0).UTC()
	seconds := until.Unix()
	profile := "0:" + sampleKey + ":"
	tests := []struct {
		name string
		step plans.Step
		want []nostr.Filter
	}{
		{"events by ID", plans.Step{Kind: plans.KindSeal, Events: []string{sampleEventID}},
			[]nostr.Filter{{IDs: []string{sampleEventID}}}},
		{"an addressable event's every version, and a replaceable one's", plans.Step{Kind: plans.KindSeal,
			Addresses: []string{sampleAddress, profile}},
			[]nostr.Filter{
				{Kinds: []nostr.Kind{30402}, Authors: []string{sampleKey}, Tags: map[string][]string{"d": {"bike-1"}}},
				{Kinds: []nostr.Kind{0}, Authors: []string{sampleKey}}}},
		{"a key's events and the gift wraps to it", plans.Step{Kind: plans.KindSeal, Keys: []string{sampleKey},
			WrapsTo: []string{sampleKey}},
			[]nostr.Filter{{Authors: []string{sampleKey}},
				{Kinds: []nostr.Kind{1059}, Tags: map[string][]string{"p": {sampleKey}}}}},
		{"up to an until", plans.Step{Kind: plans.KindDeleteEvents, Events: []string{sampleEventID},
			Keys: []string{sampleKey}, WrapsTo: []string{sampleKey}, Until: until},
			[]nostr.Filter{{IDs: []string{sampleEventID}}, {Authors: []string{sampleKey}, Until: &seconds},
				{Kinds: []nostr.Kind{1059}, Tags: map[string][]string{"p": {sampleKey}}, Until: &seconds}}},
		{"nothing they select", plans.Step{Kind: plans.KindSeal, Blobs: []string{sampleBlob}}, nil},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, err := test.step.Filters()
			if err != nil || !reflect.DeepEqual(got, test.want) {
				t.Errorf("Filters gave %+v (%v)\nwant %+v", got, err, test.want)
			}
		})
	}
	if _, err := (plans.Step{Kind: plans.KindSeal, Addresses: []string{"1:" + sampleKey + ":"}}).Filters(); !errors.Is(
		err, nostr.NotAddressable) {
		t.Errorf("Filters of an address no event has gave %v, want %v", err, nostr.NotAddressable)
	}
}
