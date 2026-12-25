package shape_test

import (
	"encoding/json"
	"slices"
	"strconv"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
	"github.com/noidme-git/NamusKit/relay/vectors"
)

// deletionInput is a request to delete, as the kit is asked to make one: who asks and when, the events it names by
// ID and by address, the kinds it names, and the reason it gives.
type deletionInput struct {
	Addresses []string     `json:"addresses"`
	Author    string       `json:"author"`
	CreatedAt int64        `json:"createdAt"`
	IDs       []string     `json:"ids"`
	Kinds     []nostr.Kind `json:"kinds"`
	Reason    string       `json:"reason"`
}

// deletionExpect is what the kit makes of a request: its unsigned event, with its ID, and the IDs and addresses it
// reads back from it; or that it refuses to make one, because a relay refuses its event.
type deletionExpect struct {
	Event   json.RawMessage  `json:"event"`
	Targets *deletionTargets `json:"targets"`
	Refused bool             `json:"refused"`
}

// deletionTargets are what a deletion's event names, each once, in order.
type deletionTargets struct {
	Addresses []string `json:"addresses"`
	IDs       []string `json:"ids"`
}

// kitDeletion is the deletion rule as a relay that takes every deletion the kit makes runs it at its strictest: each
// deletion names the kinds it deletes, any kind but a deletion's own, and by address only its author's own.
const kitDeletion = `{"rule": "deletion", "options": {"requireK": true, "ownOnly": true}}`

// The deletion rule takes every deletion the kit makes and refuses every one the kit refuses to make. The kit's event
// reads as a rumor, so its ID is the hash of its fields as the relay serialises them, and it names the targets the kit
// reads back; the event of a request the kit refuses is made as the area says, an e tag for each ID, an a for each
// address and a k for each kind. The kit has written the area, so a run without it fails.
func TestDeletionsVectors(t *testing.T) {
	c := built(t, true, kitDeletion)
	vectors.Require(t, "deletions").Run(t, func(t *testing.T, vc vectors.Case) {
		var input deletionInput
		var expect deletionExpect
		vc.Decode(t, &input, &expect)
		var event nostr.Event
		switch {
		case expect.Refused && expect.Event == nil && expect.Targets == nil:
			event = requested(input)
		case !expect.Refused && expect.Event != nil && expect.Targets != nil:
			read, err := nostr.ParseRumor(expect.Event)
			if err != nil {
				t.Fatalf("its event doesn't read as an unsigned event with its own ID: %v", err)
			}
			event = read
			checkTargets(t, event, *expect.Targets)
		default:
			t.Fatal("its expect gives neither an event with its targets nor a refusal alone")
		}
		at := time.Unix(input.CreatedAt, 0)
		in := policy.Input{Event: event, Raw: event.MarshalRumor(), Received: at, Now: at}
		verdict := c.Decide(in, &policytest.Facts{}).Verdict
		switch {
		case expect.Refused && verdict.Action != policy.Reject:
			t.Fatalf("the rule answered %q to %s; want a refusal", verdict, event.MarshalRumor())
		case !expect.Refused && verdict.Action != policy.Accept:
			t.Fatalf("the rule answered %q to %s; want it accepted", verdict, event.MarshalRumor())
		}
	})
}

// requested is the event of a request the kit refuses to make, as the area gives it: by the author, at its date, an e
// tag for each ID, an a for each address and a k for each kind, with the reason as its content.
func requested(input deletionInput) nostr.Event {
	tags := [][]string{}
	for _, id := range input.IDs {
		tags = append(tags, []string{"e", id})
	}
	for _, address := range input.Addresses {
		tags = append(tags, []string{"a", address})
	}
	for _, kind := range input.Kinds {
		tags = append(tags, []string{"k", strconv.Itoa(int(kind))})
	}
	event := nostr.Event{PubKey: input.Author, CreatedAt: input.CreatedAt, Kind: 5, Tags: tags, Content: input.Reason}
	event.ID = event.ComputeID()
	return event
}

// checkTargets checks that the event names, by ID and by address as the relay reads its tags, the targets the kit
// reads back: each once, in order.
func checkTargets(t *testing.T, event nostr.Event, want deletionTargets) {
	t.Helper()
	once := func(values []string) []string {
		values = slices.Clone(values)
		slices.Sort(values)
		return slices.Compact(values)
	}
	if got := once(event.TagValues("e")); !slices.Equal(got, want.IDs) {
		t.Fatalf("its event names the IDs %q; the kit reads back %q", got, want.IDs)
	}
	if got := once(event.TagValues("a")); !slices.Equal(got, want.Addresses) {
		t.Fatalf("its event names the addresses %q; the kit reads back %q", got, want.Addresses)
	}
}
