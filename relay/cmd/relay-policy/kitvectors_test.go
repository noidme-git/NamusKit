package main

import (
	"encoding/json"
	"strconv"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
	"github.com/noidme-git/NamusKit/relay/vectors"
)

// blockList is the kind of a person's block list, NIP-51's mute list: the one kind of list the public-listings
// template keeps.
const blockList nostr.Kind = 10000

// listsInput is a list as the kit's lists area gives one: the event its owner signed.
type listsInput struct {
	Event json.RawMessage `json:"event"`
}

// listsExpect is what the kit reads of a list: a set's identifier, its first d tag's value, and its public items,
// which a relay keeps as they came and doesn't read.
type listsExpect struct {
	Identifier  string          `json:"identifier"`
	PublicItems json.RawMessage `json:"publicItems"`
}

// The public-listings template keeps each block list in the kit's lists area, whatever public items it holds, as the
// kit writes them and reads other clients', and with private items sealed in its content; and refuses the area's
// other lists, sets of people, by their kind, which the template doesn't take. Each list is the event its owner
// signed, which verifies, at the address the kit names it by: its kind and key, and a set's first d tag. It's decided
// at its own date, from a network of its own, and opens no draft. The kit has written the area, so a run without it
// fails.
func TestListsVectors(t *testing.T) {
	source := policy.Source{Type: policy.SourceIPv4, Network: "network:lists"}
	vectors.Require(t, "lists").Run(t, func(t *testing.T, c vectors.Case) {
		var input listsInput
		var expect listsExpect
		c.Decode(t, &input, &expect)
		list, err := nostr.ParseEvent(input.Event)
		if err != nil {
			t.Fatalf("its event doesn't read: %v", err)
		}
		if err := list.Verify(); err != nil {
			t.Fatalf("its event doesn't verify: %v", err)
		}
		if address, _ := list.Address(); address.Identifier != expect.Identifier {
			t.Errorf("the relay files it under the identifier %q; the kit reads %q", address.Identifier,
				expect.Identifier)
		}
		want := "accept"
		if list.Kind != blockList {
			want = "blocked: kind " + strconv.Itoa(int(list.Kind)) + " is not accepted by this relay [kinds]"
		}
		at := time.Unix(list.CreatedAt, 0).UTC()
		tray := &draftTray{}
		in := policy.Input{Event: list, Raw: input.Event, Source: source, Received: at, Now: at}
		if got := answerTo(listingsChain(t, tray), &policytest.Facts{Now: func() time.Time { return at }}, in); got != want {
			t.Errorf("the template answered %q to a list of kind %d; want %q", got, list.Kind, want)
		}
		if drafts := tray.take(); len(drafts) != 0 {
			t.Errorf("opened drafts %+v, want none", drafts)
		}
	})
}
