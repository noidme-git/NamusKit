package nostr_test

import (
	"errors"
	"reflect"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

func TestParseClientMessageReadsWhatAClientSends(t *testing.T) {
	event, err := nostr.ParseEvent([]byte(cleanEvent))
	if err != nil {
		t.Fatal(err)
	}
	search := "cordless drill"
	tests := []struct {
		raw  string
		want nostr.ClientMessage
	}{
		{`["REQ","feed",{"kinds":[1]}]`, nostr.ClientMessage{Type: nostr.MessageRequest, Subscription: "feed",
			Filters: []nostr.Filter{{Kinds: []nostr.Kind{1}}}}},
		{`["REQ","feed",{"kinds":[1]},{"ids":["` + sampleID + `"]}]`, nostr.ClientMessage{
			Type: nostr.MessageRequest, Subscription: "feed",
			Filters: []nostr.Filter{{Kinds: []nostr.Kind{1}}, {IDs: []string{sampleID}}}}},
		{`["COUNT","listings",{"kinds":[30402],"search":"cordless drill"}]`, nostr.ClientMessage{
			Type: nostr.MessageCount, Subscription: "listings",
			Filters: []nostr.Filter{{Kinds: []nostr.Kind{30402}, Search: &search}}}},
		{`["CLOSE","feed"]`, nostr.ClientMessage{Type: nostr.MessageClose, Subscription: "feed"}},
		{`["EVENT",` + cleanEvent + `]`, nostr.ClientMessage{Type: nostr.MessageEvent, Event: event}},
		// A message of another label is given by its label alone, for the relay to answer as it does what it
		// doesn't read.
		{`["AUTH",` + cleanEvent + `]`, nostr.ClientMessage{Type: "AUTH"}},
		{`["NEG-OPEN","feed",{},"6100"]`, nostr.ClientMessage{Type: "NEG-OPEN"}},
	}
	for _, test := range tests {
		got, err := nostr.ParseClientMessage([]byte(test.raw))
		if err != nil {
			t.Errorf("%s: %v", test.raw, err)
			continue
		}
		if !reflect.DeepEqual(got, test.want) {
			t.Errorf("%s:\n got %#v\nwant %#v", test.raw, got, test.want)
		}
	}
}

// A refused message still gives what was read before the fault: its label, and the subscription of a REQ, a COUNT
// or a CLOSE once read as one, so a relay names the subscription in the CLOSED it answers a refused request with.
func TestParseClientMessageIsStrictAndGivesWhatItReadBeforeTheFault(t *testing.T) {
	tests := []struct {
		name string
		raw  string
		want strict.Errors
		read nostr.ClientMessage
	}{
		{"an object", `{"REQ":"feed"}`, strict.Errors{{Path: "$", Problem: strict.WrongType}}, nostr.ClientMessage{}},
		{"an empty array", `[]`, strict.Errors{{Path: "$", Problem: nostr.NotAMessage}}, nostr.ClientMessage{}},
		{"a label that isn't text", `[1,"feed"]`, strict.Errors{{Path: "$[0]", Problem: strict.WrongType}},
			nostr.ClientMessage{}},
		{"a REQ with no subscription", `["REQ"]`, strict.Errors{{Path: "$", Problem: nostr.NotAMessage}},
			nostr.ClientMessage{Type: nostr.MessageRequest}},
		{"a REQ with no filter", `["REQ","feed"]`, strict.Errors{{Path: "$", Problem: nostr.NoFilter}},
			nostr.ClientMessage{Type: nostr.MessageRequest, Subscription: "feed"}},
		{"a REQ whose subscription isn't text", `["REQ",7,{}]`,
			strict.Errors{{Path: "$[1]", Problem: strict.WrongType}}, nostr.ClientMessage{Type: nostr.MessageRequest}},
		{"a REQ with an empty subscription", `["REQ","",{}]`,
			strict.Errors{{Path: "$[1]", Problem: nostr.NotASubscription}},
			nostr.ClientMessage{Type: nostr.MessageRequest}},
		{"a REQ with a filter ParseFilter refuses", `["REQ","feed",{"kinds":[1]},{"kinds":[70000]}]`,
			strict.Errors{{Path: "$[3].kinds[0]", Problem: nostr.OutOfRange}},
			nostr.ClientMessage{Type: nostr.MessageRequest, Subscription: "feed"}},
		{"a REQ with a filter that's null", `["REQ","feed",null]`,
			strict.Errors{{Path: "$[2]", Problem: strict.WrongType}},
			nostr.ClientMessage{Type: nostr.MessageRequest, Subscription: "feed"}},
		{"a REQ with a filter that's a list", `["REQ","feed",[]]`,
			strict.Errors{{Path: "$[2]", Problem: strict.WrongType}},
			nostr.ClientMessage{Type: nostr.MessageRequest, Subscription: "feed"}},
		{"a COUNT with no filter", `["COUNT","listings"]`, strict.Errors{{Path: "$", Problem: nostr.NoFilter}},
			nostr.ClientMessage{Type: nostr.MessageCount, Subscription: "listings"}},
		{"a CLOSE with no subscription", `["CLOSE"]`, strict.Errors{{Path: "$", Problem: nostr.NotAMessage}},
			nostr.ClientMessage{Type: nostr.MessageClose}},
		{"a CLOSE with more", `["CLOSE","feed",1]`, strict.Errors{{Path: "$", Problem: nostr.NotAMessage}},
			nostr.ClientMessage{Type: nostr.MessageClose}},
		{"a CLOSE whose subscription is over 64 bytes",
			`["CLOSE","` + "0123456789012345678901234567890123456789012345678901234567890123x" + `"]`,
			strict.Errors{{Path: "$[1]", Problem: nostr.NotASubscription}}, nostr.ClientMessage{Type: nostr.MessageClose}},
		{"an EVENT with no event", `["EVENT"]`, strict.Errors{{Path: "$", Problem: nostr.NotAMessage}},
			nostr.ClientMessage{Type: nostr.MessageEvent}},
		{"an EVENT with more", `["EVENT",` + cleanEvent + `,1]`, strict.Errors{{Path: "$", Problem: nostr.NotAMessage}},
			nostr.ClientMessage{Type: nostr.MessageEvent}},
		{"an event ParseEvent refuses", `["EVENT",` + edited(`"kind":1`, `"kind":70000`) + `]`,
			strict.Errors{{Path: "$[1].kind", Problem: nostr.OutOfRange}}, nostr.ClientMessage{Type: nostr.MessageEvent}},
		{"data after the message", `["CLOSE","feed"] []`, strict.Errors{{Path: "$", Problem: strict.TrailingData}},
			nostr.ClientMessage{}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, err := nostr.ParseClientMessage([]byte(test.raw))
			var refusals strict.Errors
			if !errors.As(err, &refusals) || !slices.Equal(refusals, test.want) {
				t.Errorf("got %v, want %v", err, test.want)
			}
			if !reflect.DeepEqual(got, test.read) {
				t.Errorf("read\n got %#v\nwant %#v", got, test.read)
			}
		})
	}
}
