//go:build harness

package harness_test

import (
	"context"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/harness"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// notesOnly is a write policy that takes notes (kind 1) alone.
const notesOnly = `{"v":1,"rules":[{"rule":"kinds","options":{"accept":[1]}}]}`

func TestTheRelayTakesAnEventThroughItsWritePolicy(t *testing.T) {
	relay := harness.Start(t, harness.Options{Profile: []byte(notesOnly)})
	signer := nostrtest.NewSigner("harness-author")
	ctx := context.Background()
	sign := func(kind nostr.Kind, content string) nostr.Event {
		event, err := signer.Sign(ctx, nostr.Event{CreatedAt: time.Now().Unix(), Kind: kind, Tags: [][]string{},
			Content: content})
		if err != nil {
			t.Fatal(err)
		}
		return event
	}
	note, reaction := sign(1, "a note the policy takes"), sign(7, "+")

	if answer := relay.Publish(t, note); !answer.Accepted {
		t.Fatalf("the relay refused a note its write policy takes: %q", answer.Text)
	}
	if answer := relay.Publish(t, reaction); answer.Accepted ||
		!strings.Contains(answer.Text, "kind 7 is not accepted by this relay") {
		t.Errorf("the relay answered a reaction its write policy refuses with %+v, want the policy's refusal", answer)
	}

	source, err := follow.NewSocketSource(relay.URL(), follow.SocketOptions{
		Dial: ws.DialOptions{Options: ws.Options{MaxMessage: 1 << 20}}})
	if err != nil {
		t.Fatal(err)
	}
	events, err := source.Events(ctx, nostr.Filter{IDs: []string{note.ID, reaction.ID}}, false)
	if err != nil {
		t.Fatal(err)
	}
	var served []string
	for event, err := range events {
		if err != nil {
			t.Fatal(err)
		}
		served = append(served, event.ID)
	}
	if !slices.Equal(served, []string{note.ID}) {
		t.Errorf("the relay serves %q, want the note alone", served)
	}
}
