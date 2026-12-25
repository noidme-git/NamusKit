package plans_test

import (
	"context"
	"encoding/json"
	"errors"
	"reflect"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/vectors"
)

// kitRelay is the relay a relay's tests play in the kit's vanish area: its requests name it, another relay, or every
// relay.
const kitRelay = "wss://relay.example.com"

// kitVanisher is the seed of the test key that asks to vanish in the kit's vanish area, which the kits work out as
// nostrtest does.
const kitVanisher = "vanish-author"

// vanishInput is a request to vanish as the kit is asked to make one: who asks, when, whether of every relay, the
// relays it names, and why.
type vanishInput struct {
	Author     string   `json:"author"`
	CreatedAt  int64    `json:"createdAt"`
	Everywhere bool     `json:"everywhere"`
	Reason     string   `json:"reason"`
	Relays     []string `json:"relays"`
}

// vanishExpect is what the kit makes of a request: its unsigned event, with its ID; or that it refuses to make one.
type vanishExpect struct {
	Event   json.RawMessage `json:"event"`
	Refused bool            `json:"refused"`
}

// The relay plans each request to vanish the kit makes that asks it or every relay, as TestVanishPlan's plan does:
// for the key that asks, up to the request's date. It plans nothing for a request that asks only another relay, and
// refuses one the kit refuses to make, which names no relay or a web page's address rather than a relay's, as naming
// no relay of its own (ErrNotThisRelay). Each request comes signed by the kit's test key, with the ID the kit gives
// it; a refused one is made as it was asked, with a relay tag for each relay it names. The kit has written the area,
// so a run without it fails.
func TestVanishVectors(t *testing.T) {
	signer := nostrtest.NewSigner(kitVanisher)
	in := fullInstance()
	in.Relays = []string{kitRelay}
	vectors.Require(t, "vanish").Run(t, func(t *testing.T, c vectors.Case) {
		var input vanishInput
		var expect vanishExpect
		c.Decode(t, &input, &expect)
		if input.Author != signer.PublicKey() {
			t.Fatalf("its author is %s; want the key the seed %q works out, %s", input.Author, kitVanisher,
				signer.PublicKey())
		}
		var request nostr.Event
		switch {
		case expect.Event != nil && !expect.Refused:
			request = signedRumor(t, signer, expect.Event)
		case expect.Event == nil && expect.Refused:
			request = askedToVanish(t, signer, input)
		default:
			t.Fatal("its expect gives neither a request nor a refusal alone")
		}
		asked := input.Everywhere || slices.Contains(input.Relays, kitRelay)
		plan, err := plans.Vanish{Case: rightsCase(input.Author), Request: request}.Plan(in)
		if expect.Refused || !asked {
			if !errors.Is(err, plans.ErrNotThisRelay) || !reflect.DeepEqual(plan, plans.Plan{}) {
				t.Fatalf("a request asking %q, everywhere %v, planned %+v, %v; want nothing, ErrNotThisRelay",
					input.Relays, input.Everywhere, plan, err)
			}
			return
		}
		if err != nil {
			t.Fatalf("a request asking %q, everywhere %v: Plan: %v", input.Relays, input.Everywhere, err)
		}
		written, err := json.Marshal(plan)
		if want := vanishPlanJSON(input.Author, input.CreatedAt); err != nil || string(written) != want {
			t.Errorf("a request asking %q, everywhere %v:\n got %s, %v\nwant %s", input.Relays, input.Everywhere,
				written, err, want)
		}
	})
}

// signedRumor is the kit's unsigned request, read as a rumor, whose ID is the hash of its fields as the relay
// serialises them, signed by signer: its ID stays the kit's.
func signedRumor(t *testing.T, signer nostrtest.Signer, raw json.RawMessage) nostr.Event {
	t.Helper()
	unsigned, err := nostr.ParseRumor(raw)
	if err != nil {
		t.Fatalf("its request doesn't read as an unsigned event with its own ID: %v", err)
	}
	signed, err := signer.Sign(context.Background(), unsigned)
	if err != nil {
		t.Fatal(err)
	}
	if signed.ID != unsigned.ID {
		t.Fatalf("the request signed has the ID %s; the kit gives %s", signed.ID, unsigned.ID)
	}
	return signed
}

// askedToVanish is the request to vanish a refused case asked for, which the kit refuses to make, signed by signer:
// of kind 62, at its date, with its reason, and a relay tag for each relay it names, or for every relay.
func askedToVanish(t *testing.T, signer nostrtest.Signer, input vanishInput) nostr.Event {
	t.Helper()
	tags := [][]string{}
	for _, relay := range input.Relays {
		tags = append(tags, []string{"relay", relay})
	}
	if input.Everywhere {
		tags = append(tags, []string{"relay", "ALL_RELAYS"})
	}
	request, err := signer.Sign(context.Background(),
		nostr.Event{CreatedAt: input.CreatedAt, Kind: 62, Tags: tags, Content: input.Reason})
	if err != nil {
		t.Fatal(err)
	}
	return request
}
