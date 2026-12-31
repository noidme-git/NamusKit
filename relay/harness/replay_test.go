package harness

import (
	"context"
	"errors"
	"fmt"
	"maps"
	"reflect"
	"slices"
	"strconv"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
)

// Replaying a store case. strfry reads its own clock, so a fact's tagged test sends a store case as the store-rules
// vectors say a relay that can't set its clock is sent one: every date moved by one amount, and each event signed
// again by a key of the replay's own (replay). The steps strfry serves, and its answers, still name the case's steps.

// replayTries is how many sets of keys replay tries before it gives up keeping the order of the IDs of the events
// that share a date. A try keeps the order of each two such events with a chance of one in two, so for a case with up
// to three such pairs every one of 256 tries fails by a chance below 2^-40; and each run tries the same keys, so a
// case that replays once replays on every run, as the tests check for each case the vectors hold.
const replayTries = 256

// replay makes the case's input afresh for a relay that reads its own clock, as the store-rules vectors say a relay
// that can't set its clock is sent a case: every date moved by one amount, so the first step arrives at start, which
// moves each step's arrival, each event's date and expiration tag, and the date the case reads the relay at; each
// event signed again by a key of the replay's own for its author, worked out from seed; and each tag that names one
// of the case's events (e), an author (p) or an address (a) naming it afresh. An event two steps send is made afresh
// once, and the events that share a date keep the order of their IDs, by which NIP-01 breaks a tie of two versions.
func (c storeCase) replay(start int64, seed string) (storeInput, error) {
	if len(c.input.Steps) == 0 {
		return storeInput{}, errors.New("a case with no step can't be replayed")
	}
	originals := map[string]nostr.Event{}
	for _, step := range c.input.Steps {
		originals[step.Event.ID] = step.Event
	}
	for try := range replayTries {
		r := replayer{shift: start - c.input.Steps[0].ReceivedAt, seed: seed + " " + strconv.Itoa(try),
			originals: originals, signers: map[string]nostrtest.Signer{}, made: map[string]nostr.Event{},
			making: map[string]bool{}}
		input := storeInput{ReadAt: c.input.ReadAt + r.shift}
		for _, step := range c.input.Steps {
			event, err := r.event(step.Event.ID)
			if err != nil {
				return storeInput{}, err
			}
			input.Steps = append(input.Steps, storeStep{Event: event, ReceivedAt: step.ReceivedAt + r.shift})
		}
		if keepsTies(c.input.Steps, input.Steps) {
			return input, nil
		}
	}
	return storeInput{}, fmt.Errorf("none of %d sets of keys keeps the order of the IDs of the events that share a "+
		"date", replayTries)
}

// replayer is one try at making a case's events afresh: their dates moved by shift, and their authors' keys worked
// out from seed.
type replayer struct {
	shift     int64
	seed      string
	originals map[string]nostr.Event      // the case's events, by their IDs
	signers   map[string]nostrtest.Signer // the key afresh of each author, by the author's key in the case
	made      map[string]nostr.Event      // the events made afresh, by their IDs in the case
	making    map[string]bool             // the events being made, by their IDs in the case
}

// signer is the key afresh of the author whose key in the case is given.
func (r *replayer) signer(key string) nostrtest.Signer {
	signer, made := r.signers[key]
	if !made {
		signer = nostrtest.NewSigner(r.seed + " " + key)
		r.signers[key] = signer
	}
	return signer
}

// event gives the case's event with the ID given, made afresh: the first time it's asked for, it makes it, and each
// of the case's events it names in an e tag first.
func (r *replayer) event(id string) (nostr.Event, error) {
	if event, made := r.made[id]; made {
		return event, nil
	}
	if r.making[id] {
		return nostr.Event{}, errors.New("an event names itself, through the e tags of the case's events")
	}
	r.making[id] = true
	original := r.originals[id]
	tags := make([][]string, 0, len(original.Tags))
	for _, tag := range original.Tags {
		tag, err := r.tag(slices.Clone(tag))
		if err != nil {
			return nostr.Event{}, err
		}
		tags = append(tags, tag)
	}
	event, err := r.signer(original.PubKey).Sign(context.Background(), nostr.Event{
		CreatedAt: original.CreatedAt + r.shift, Kind: original.Kind, Tags: tags, Content: original.Content})
	if err != nil {
		return nostr.Event{}, err
	}
	r.made[id] = event
	return event, nil
}

// tag gives tag, one of an event's tags, named afresh: an e tag that names one of the case's events, a p tag, an a
// tag that names an address, and an expiration tag; any other as it is.
func (r *replayer) tag(tag []string) ([]string, error) {
	if len(tag) < 2 {
		return tag, nil
	}
	switch tag[0] {
	case "e":
		if _, inCase := r.originals[tag[1]]; inCase {
			named, err := r.event(tag[1])
			if err != nil {
				return nil, err
			}
			tag[1] = named.ID
		}
	case "p":
		tag[1] = r.signer(tag[1]).PublicKey()
	case "a":
		if address, err := nostr.ParseAddress(tag[1]); err == nil {
			address.PubKey = r.signer(address.PubKey).PublicKey()
			tag[1] = address.String()
		}
	case "expiration":
		date, err := strconv.ParseInt(tag[1], 10, 64)
		if err != nil {
			return nil, errors.New("an expiration tag that gives no date")
		}
		tag[1] = strconv.FormatInt(date+r.shift, 10)
	}
	return tag, nil
}

// keepsTies reports whether the steps made afresh keep the order of the IDs of each two events of the case's steps
// that share a date.
func keepsTies(original, afresh []storeStep) bool {
	for first := range original {
		for second := range original {
			a, b := original[first].Event, original[second].Event
			if a.CreatedAt == b.CreatedAt && a.ID < b.ID && afresh[first].Event.ID >= afresh[second].Event.ID {
				return false
			}
		}
	}
	return true
}

// replayStart is the date the tests replay each case from: later than any case's own dates.
const replayStart = 1893456000

func TestReplayMovesEveryDateByOneAmountAndSignsEachEventAfresh(t *testing.T) {
	for name, c := range storeCases(t) {
		t.Run(name, func(t *testing.T) {
			input, err := c.replay(replayStart, "harness-replay")
			if err != nil {
				t.Fatal(err)
			}
			if len(input.Steps) != len(c.input.Steps) {
				t.Fatalf("got %d steps, want the case's %d", len(input.Steps), len(c.input.Steps))
			}
			shift := replayStart - c.input.Steps[0].ReceivedAt
			if input.ReadAt != c.input.ReadAt+shift {
				t.Errorf("read at %d, want %d", input.ReadAt, c.input.ReadAt+shift)
			}
			keys := map[string]string{} // each author's key afresh, by the case's key
			for index, step := range input.Steps {
				event, original := step.Event, c.input.Steps[index].Event
				if step.ReceivedAt != c.input.Steps[index].ReceivedAt+shift || event.CreatedAt != original.CreatedAt+shift {
					t.Errorf("step %d arrives at %d dated %d, want both moved by %d", index, step.ReceivedAt,
						event.CreatedAt, shift)
				}
				if event.Kind != original.Kind || event.Content != original.Content || len(event.Tags) != len(original.Tags) {
					t.Errorf("step %d is another event than the case's: %+v, from %+v", index, event, original)
				}
				if err := event.Verify(); err != nil {
					t.Errorf("step %d isn't signed afresh: %v", index, err)
				}
				if key, seen := keys[original.PubKey]; event.PubKey == original.PubKey || seen && key != event.PubKey {
					t.Errorf("step %d is signed by %s, its author %s, whose key afresh is %s", index, event.PubKey,
						original.PubKey, key)
				}
				keys[original.PubKey] = event.PubKey
				expiry, expires, _ := original.Expiration()
				got, gotExpires, err := event.Expiration()
				if gotExpires != expires || err != nil || expires && got != expiry+shift {
					t.Errorf("step %d expires at %d (%v, %v), want %d moved by %d", index, got, gotExpires, err, expiry,
						shift)
				}
			}
			if afresh := slices.Compact(slices.Sorted(maps.Values(keys))); len(afresh) != len(keys) {
				t.Errorf("the case's %d authors are signed for by %d keys", len(keys), len(afresh))
			}
		})
	}
}

func TestReplayNamesTheCasesEventsAndAddressesAfreshAndKeepsTheirOrder(t *testing.T) {
	for name, c := range storeCases(t) {
		t.Run(name, func(t *testing.T) {
			input, err := c.replay(replayStart, "harness-replay")
			if err != nil {
				t.Fatal(err)
			}
			if len(input.Steps) != len(c.input.Steps) {
				t.Fatalf("got %d steps, want the case's %d", len(input.Steps), len(c.input.Steps))
			}
			ids, keys := map[string]string{}, map[string]string{} // afresh, by the case's
			for index, step := range input.Steps {
				original := c.input.Steps[index].Event
				if id, seen := ids[original.ID]; seen && id != step.Event.ID {
					t.Errorf("step %d sends the event an earlier step sent as another", index)
				}
				ids[original.ID], keys[original.PubKey] = step.Event.ID, step.Event.PubKey
			}
			if afresh := slices.Compact(slices.Sorted(maps.Values(ids))); len(afresh) != len(ids) {
				t.Errorf("the case's %d events are made afresh as %d", len(ids), len(afresh))
			}
			for index, step := range input.Steps {
				for at, tag := range step.Event.Tags {
					want := slices.Clone(c.input.Steps[index].Event.Tags[at])
					switch tagName := want[0]; {
					case tagName == "expiration":
						continue // TestReplayMovesEveryDateByOneAmountAndSignsEachEventAfresh checks its date
					case tagName == "e" && ids[want[1]] != "":
						want[1] = ids[want[1]]
					case tagName == "p" && keys[want[1]] != "":
						want[1] = keys[want[1]]
					case tagName == "a":
						if address, err := nostr.ParseAddress(want[1]); err == nil && keys[address.PubKey] != "" {
							address.PubKey = keys[address.PubKey]
							want[1] = address.String()
						}
					}
					if !slices.Equal(tag, want) {
						t.Errorf("step %d's tag %d is %q, want %q", index, at, tag, want)
					}
				}
			}
			for first := range input.Steps {
				for second := range input.Steps {
					a, b := c.input.Steps[first].Event, c.input.Steps[second].Event
					if a.CreatedAt == b.CreatedAt && a.ID < b.ID && input.Steps[first].Event.ID >= input.Steps[second].Event.ID {
						t.Errorf("steps %d and %d share a date, and their IDs afresh aren't in the case's order", first,
							second)
					}
				}
			}
		})
	}
}

func TestReplayIsTheSameEachRunAndItsSeedsKeys(t *testing.T) {
	c := storeCases(t)["a-deletion-by-address-takes-the-versions-up-to-its-date"]
	once, err := c.replay(replayStart, "harness-replay")
	if err != nil {
		t.Fatal(err)
	}
	again, err := c.replay(replayStart, "harness-replay")
	if err != nil || !reflect.DeepEqual(once, again) {
		t.Errorf("a second replay gave %+v, %v; want %+v again", again, err, once)
	}
	other, err := c.replay(replayStart, "another-replay")
	if err != nil || other.Steps[0].Event.PubKey == once.Steps[0].Event.PubKey {
		t.Errorf("another seed gave the author the key %s (%v), as the first did", other.Steps[0].Event.PubKey, err)
	}
}

func TestReplayRefusesACaseWithNoStep(t *testing.T) {
	if _, err := (storeCase{}).replay(replayStart, "harness-replay"); err == nil {
		t.Error("replayed a case with no step")
	}
}
