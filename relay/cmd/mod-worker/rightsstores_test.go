package main

import (
	"context"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/follow/followtest"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
)

// TestTheOperatorsLabelsAboutAKeyAreThoseThatNameItOrWhatItWrote: of the labels the relay stores, About gives the
// operator's that name the key, one of its events, or the address of one of its replaceable or addressable events,
// and no label that names something else, or that someone else signed.
func TestTheOperatorsLabelsAboutAKeyAreThoseThatNameItOrWhatItWrote(t *testing.T) {
	person, operator, other := nostrtest.NewSigner("person"), nostrtest.NewSigner(operatorSeed),
		nostrtest.NewSigner("someone else")
	at := start.Add(-time.Hour)
	sign := func(signer nostrtest.Signer, event nostr.Event) nostr.Event {
		t.Helper()
		at = at.Add(time.Second)
		event.CreatedAt = at.Unix()
		signed, err := signer.Sign(context.Background(), event)
		if err != nil {
			t.Fatal(err)
		}
		return signed
	}
	note := sign(person, nostr.Event{Kind: 1, Content: "a note"})
	listing := sign(person, nostr.Event{Kind: 30402, Tags: [][]string{{"d", "bicycle"}}})
	profile := sign(person, nostr.Event{Kind: 0, Content: "{}"})
	source := followtest.NewSource()
	source.Store(note, listing, profile)
	label := func(signer nostrtest.Signer, names ...string) nostr.Event {
		return sign(signer, nostr.Event{Kind: labelKind, Tags: [][]string{{"L", "moderation"},
			{"l", "warning", "moderation"}, names}})
	}
	tests := []struct {
		name  string
		label nostr.Event
		about bool
	}{
		{"the key", label(operator, "p", person.PublicKey()), true},
		{"one of its events", label(operator, "e", note.ID), true},
		{"an addressable event's address", label(operator, "a", "30402:"+person.PublicKey()+":bicycle"), true},
		{"a replaceable event's address", label(operator, "a", "0:"+person.PublicKey()+":"), true},
		{"an address it has no event at", label(operator, "a", "30402:"+person.PublicKey()+":car"), false},
		{"another key", label(operator, "p", other.PublicKey()), false},
		{"another's event", label(operator, "e", label(other, "p", other.PublicKey()).ID), false},
		{"the key, signed by someone else", label(other, "p", person.PublicKey()), false},
	}
	for _, tc := range tests {
		source.Store(tc.label)
	}
	labels, err := relayLabels{stored: source, operator: operator.PublicKey()}.About(context.Background(),
		person.PublicKey())
	if err != nil {
		t.Fatalf("About: %v", err)
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			got := slices.ContainsFunc(labels, func(e nostr.Event) bool { return e.ID == tc.label.ID })
			if got != tc.about {
				t.Errorf("the label naming %s is given: %v, want %v", tc.name, got, tc.about)
			}
		})
	}
}
