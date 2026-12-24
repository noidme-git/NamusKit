package rights_test

import (
	"context"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/rights"
)

func TestAVanishedKeysEventsDatedUpToItsRequestAreRefusedAfterwards(t *testing.T) {
	w := newRelayWorld(t)
	if _, err := w.rights.Vanish(context.Background(), vanishRequest(t, thisRelay)); err != nil {
		t.Fatalf("Vanish: %v", err)
	}
	list, now := w.relay.bans(), w.clock.Now()
	fresh := signed(t, "alice", nostr.Event{CreatedAt: now.Unix(), Kind: 1, Content: "a new start"})
	tests := []struct {
		name    string
		event   nostr.Event
		refused bool
	}{
		{"a copy of alice's note, sent again", w.note, true},
		{"a copy of her listing, sent again", w.listing, true},
		{"her event of the request's own second", w.sameSecond, true},
		{"her event dated after the request", w.afterwards, false},
		{"a new event of hers", fresh, false},
		{"bob's note", w.bobsNote, false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			entry, refused := list.MatchEvent(test.event, now)
			if refused != test.refused || refused && entry.Subject != bans.Vanished {
				t.Errorf("MatchEvent = %+v, %v; want refused %v, by the vanished entry", entry, refused, test.refused)
			}
		})
	}
}

func TestAVanishingLeavesTheKeysVanishedEntryInForce(t *testing.T) {
	w := newRelayWorld(t)
	number, err := w.rights.Vanish(context.Background(), vanishRequest(t, thisRelay))
	if err != nil {
		t.Fatalf("Vanish: %v", err)
	}
	entry, found := w.relay.bans().Match(bans.Vanished, keyOf("alice"), w.clock.Now())
	if !found || entry.Why != rights.ReasonVanish || entry.Ticket != number.String() ||
		!entry.At.Equal(vanishedAt().Add(time.Second)) || !entry.Until.IsZero() {
		t.Errorf("the vanished entry in force is %+v, %v; want alice's, on the request's case's ticket, dated a "+
			"second after her request, for good", entry, found)
	}
}
