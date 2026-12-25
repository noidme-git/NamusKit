package monitor_test

import (
	"context"
	"slices"
	"strconv"
	"testing"

	"github.com/noidme-git/NamusKit/relay/monitor"
	"github.com/noidme-git/NamusKit/relay/monitor/monitortest"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
)

// readCap is the tests' cap on one read: the most events a relay gives one REQ.
const readCap = 3

// crowdOf is three times readCap events of kind, each with tags, from other keys than the monitor's, dated in the
// second the canaries date their events in.
func crowdOf(t *testing.T, kind nostr.Kind, tags [][]string) []nostr.Event {
	t.Helper()
	crowd := make([]nostr.Event, 3*readCap)
	for index := range crowd {
		signed, err := nostrtest.NewSigner("crowd "+strconv.Itoa(index)).Sign(context.Background(),
			nostr.Event{Kind: kind, CreatedAt: start().Unix(), Tags: tags})
		if err != nil {
			t.Fatal(err)
		}
		crowd[index] = signed
	}
	return crowd
}

// A relay gives a read no more than its cap, newest first, so others who date many events into one second, after a
// canary's event of that second, push it past the cap of a read that asks for the second's events. The canaries
// read their own events by what no one else can match: the accepted canary by its event's ID, and search's canary
// among the monitor's own listings. So they read through the relay's own sockets, as people do, and no crowd hides
// what they look for.
func TestACrowdedSecondHidesNoCanarysEventPastTheRelaysCapOnARead(t *testing.T) {
	me := monitorKey().PublicKey()
	tests := []struct {
		name string
		kind nostr.Kind
		// tags are the crowd's tags: those of the canary's own event.
		tags [][]string
		// searched is whether the canary looks for its event on a search relay that indexes the relay it wrote to.
		searched bool
		canary   func(writer, reader monitor.Relay) (monitor.Canary, error)
		// crowded is a read of the canary's second without what the canary reads by, which the crowd crowds.
		crowded nostr.Filter
	}{
		{"the relay's accepted canary, which reads its event back by its ID", acceptedKind, [][]string{{"p", me}}, false,
			func(writer, _ monitor.Relay) (monitor.Canary, error) {
				return monitor.Accepted("relay.accepted", writer, acceptedKind)
			}, nostr.Filter{Kinds: []nostr.Kind{acceptedKind}, Tags: map[string][]string{"p": {me}}}},
		{"search's canary, which searches the monitor's own listings", 30402,
			[][]string{{"d", "canary"}, {"t", "canary-reserved"}, {"g", "u4pruy"}}, true,
			func(writer, reader monitor.Relay) (monitor.Canary, error) {
				return monitor.Search("search.listing", writer, reader, listing())
			}, nostr.Filter{Kinds: []nostr.Kind{30402}, Tags: map[string][]string{"t": {"canary-reserved"}}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			writer := monitortest.NewRelay()
			crowd := crowdOf(t, test.kind, test.tags)
			writer.Crowd = func(taken nostr.Event) []nostr.Event {
				if taken.Kind != test.kind || taken.PubKey != me {
					return nil
				}
				return crowd
			}
			reader := writer
			if test.searched {
				reader = monitortest.NewRelay()
				reader.Indexes = writer
			}
			reader.Cap = readCap
			writer.Serve(t)
			if test.searched {
				reader.Serve(t)
			}
			c := newClock()
			canary, err := test.canary(relayOf(writer, c), relayOf(reader, c))
			if err != nil {
				t.Fatal(err)
			}
			ctx, cancel := context.WithCancel(context.Background())
			defer cancel()
			done := make(chan error, 1)
			go func() { done <- canary.Check(ctx) }()
		checking:
			for {
				select {
				case err := <-done:
					if err != nil {
						t.Fatalf("the canary failed in a crowded second: %v", err)
					}
					break checking
				case wait := <-c.waits:
					if wait == monitor.SearchPoll {
						t.Fatal("the canary's first search didn't find its listing in a crowded second")
					}
				}
			}

			own := slices.IndexFunc(writer.Events(), func(e nostr.Event) bool {
				return e.Kind == test.kind && e.PubKey == me
			})
			if own < 0 {
				t.Fatal("the relay keeps no event of the canary's")
			}
			ownID := writer.Events()[own].ID
			if slices.ContainsFunc(reader.Given(test.crowded), func(e nostr.Event) bool { return e.ID == ownID }) {
				t.Error("a read of the canary's second gives its event: the crowd doesn't push it past the cap")
			}
		})
	}
}
