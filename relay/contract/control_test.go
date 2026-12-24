package contract_test

import (
	"errors"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

func TestEvictionsAreValidated(t *testing.T) {
	tests := []struct {
		name     string
		eviction contract.Eviction
		want     strict.Errors
	}{
		{"an event", contract.Eviction{IDs: []string{eventID}}, nil},
		{"every version at an address", contract.Eviction{Addresses: []string{listing}}, nil},
		{"every event by a key", contract.Eviction{Keys: []string{author}}, nil},
		{"a blob", contract.Eviction{Hashes: []string{photo}}, nil},
		{"all four at once", contract.Eviction{IDs: []string{eventID}, Addresses: []string{listing},
			Keys: []string{author}, Hashes: []string{photo}}, nil},
		{"nothing", contract.Eviction{}, strict.Errors{{Path: "$", Problem: nostr.NoValue}}},
		{"empty lists", contract.Eviction{IDs: []string{}, Hashes: []string{}},
			strict.Errors{{Path: "$", Problem: nostr.NoValue}}},
		{"an ID in capitals, after a good one", contract.Eviction{IDs: []string{eventID, "E1" + zeros62}},
			strict.Errors{{Path: "$.ids[1]", Problem: nostr.NotLowercaseHex}}},
		{"a short key", contract.Eviction{Keys: []string{"a7"}},
			strict.Errors{{Path: "$.keys[0]", Problem: nostr.NotLowercaseHex}}},
		{"a hash that's a key's length but not hex", contract.Eviction{Hashes: []string{"zz" + zeros62}},
			strict.Errors{{Path: "$.hashes[0]", Problem: nostr.NotLowercaseHex}}},
		{"an address with no key", contract.Eviction{Addresses: []string{"30402:bike-42"}},
			strict.Errors{{Path: "$.addresses[0]", Problem: nostr.NotAnAddress}}},
		{"the address of a regular kind", contract.Eviction{Addresses: []string{"1:" + author + ":"}},
			strict.Errors{{Path: "$.addresses[0]", Problem: nostr.NotAddressable}}},
		{"a problem in each list, in the order the JSON gives them", contract.Eviction{IDs: []string{""},
			Addresses: []string{""}, Keys: []string{""}, Hashes: []string{""}}, strict.Errors{
			{Path: "$.ids[0]", Problem: nostr.NotLowercaseHex},
			{Path: "$.addresses[0]", Problem: nostr.NotAnAddress},
			{Path: "$.keys[0]", Problem: nostr.NotLowercaseHex},
			{Path: "$.hashes[0]", Problem: nostr.NotLowercaseHex}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			err := test.eviction.Validate()
			if test.want == nil {
				if err != nil {
					t.Fatalf("refused: %v", err)
				}
				return
			}
			got, isErrors := errors.AsType[strict.Errors](err)
			if !isErrors || !slices.Equal(got, test.want) {
				t.Errorf("got %v, want %v", err, test.want)
			}
		})
	}
}

func TestAnEvictionWithMoreProblemsThanAnErrorsGivesStopsAtItsBound(t *testing.T) {
	bad := make([]string, strict.MaximumRefusals+5)
	err := contract.Eviction{IDs: bad}.Validate()
	got, isErrors := errors.AsType[strict.Errors](err)
	if !isErrors || len(got) != strict.MaximumRefusals+1 || got[len(got)-1].Problem != strict.TooManyRefusals {
		t.Errorf("got %v, want %d refusals and then %q", err, strict.MaximumRefusals, strict.TooManyRefusals)
	}
}

func TestHealthIsValidated(t *testing.T) {
	tests := []struct {
		name   string
		health contract.Health
		want   error
	}{
		{"ready, with nothing more to say", contract.Health{Ready: true}, nil},
		{"rebuilding", contract.Health{State: "rebuilding"}, nil},
		{"a state with a dot and a digit", contract.Health{Ready: true, State: "live.2"}, nil},
		{"a state in capitals", contract.Health{State: "Live"}, contract.BadName},
		{"a state with a space", contract.Health{State: "catching up"}, contract.BadName},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if err := test.health.Validate(); !errors.Is(err, test.want) || (err == nil) != (test.want == nil) {
				t.Errorf("got %v, want %v", err, test.want)
			}
		})
	}
}
