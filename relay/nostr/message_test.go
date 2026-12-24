package nostr_test

import (
	"errors"
	"reflect"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

func TestAClientsMessagesAreWrittenAsNIP01GivesThem(t *testing.T) {
	since := int64(10)
	request, err := nostr.RequestMessage("feed", nostr.Filter{Kinds: []nostr.Kind{1}, Since: &since},
		nostr.Filter{IDs: []string{sampleID}})
	if err != nil {
		t.Fatalf("RequestMessage: %v", err)
	}
	if want := `["REQ","feed",{"kinds":[1],"since":10},{"ids":["` + sampleID + `"]}]`; string(request) != want {
		t.Errorf("RequestMessage:\n got %s\nwant %s", request, want)
	}
	closing, err := nostr.CloseMessage(`a "sub"`)
	if err != nil {
		t.Fatalf("CloseMessage: %v", err)
	}
	if want := `["CLOSE","a \"sub\""]`; string(closing) != want {
		t.Errorf("CloseMessage:\n got %s\nwant %s", closing, want)
	}
}

func TestAClientsMessagesAreRefusedWhenNoRelayReadsThem(t *testing.T) {
	long := strings.Repeat("s", 65)
	tests := []struct {
		name string
		send func() ([]byte, error)
		want error
	}{
		{"a request with no filter", func() ([]byte, error) { return nostr.RequestMessage("feed") }, nostr.NoFilter},
		{"an empty subscription", func() ([]byte, error) {
			return nostr.RequestMessage("", nostr.Filter{})
		}, nostr.NotASubscription},
		{"a subscription over 64 bytes", func() ([]byte, error) {
			return nostr.RequestMessage(long, nostr.Filter{})
		}, nostr.NotASubscription},
		{"a close of an empty subscription", func() ([]byte, error) { return nostr.CloseMessage("") },
			nostr.NotASubscription},
		{"a filter ParseFilter refuses", func() ([]byte, error) {
			return nostr.RequestMessage("feed", nostr.Filter{Kinds: []nostr.Kind{70000}})
		}, strict.Errors{{Path: "$.kinds[0]", Problem: nostr.OutOfRange}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			written, err := test.send()
			var refusals strict.Errors
			switch {
			case err == nil:
				t.Fatalf("wrote %s, want a refusal", written)
			case errors.As(test.want, &refusals):
				var got strict.Errors
				if !errors.As(err, &got) || !slices.Equal(got, refusals) {
					t.Errorf("got %v, want %v", err, test.want)
				}
			case !errors.Is(err, test.want):
				t.Errorf("got %v, want %v", err, test.want)
			}
		})
	}
	if _, err := nostr.RequestMessage(strings.Repeat("s", 64), nostr.Filter{}); err != nil {
		t.Errorf("a subscription of 64 bytes: %v", err)
	}
}

func TestParseRelayMessageReadsWhatARelaySends(t *testing.T) {
	event, err := nostr.ParseEvent([]byte(cleanEvent))
	if err != nil {
		t.Fatal(err)
	}
	tests := []struct {
		raw  string
		want nostr.RelayMessage
	}{
		{`["EVENT","feed",` + cleanEvent + `]`, nostr.RelayMessage{Type: nostr.MessageEvent, Subscription: "feed",
			Event: event}},
		{`["EOSE","feed"]`, nostr.RelayMessage{Type: nostr.MessageEndOfStored, Subscription: "feed"}},
		{`["CLOSED","feed","rate-limited: slow down"]`, nostr.RelayMessage{Type: nostr.MessageClosed,
			Subscription: "feed", Text: "rate-limited: slow down"}},
		{`["CLOSED","feed",""]`, nostr.RelayMessage{Type: nostr.MessageClosed, Subscription: "feed"}},
		{`["NOTICE","the relay restarts at noon"]`, nostr.RelayMessage{Type: nostr.MessageNotice,
			Text: "the relay restarts at noon"}},
		// A message of another label is given by its label alone, for the client to take or leave.
		{`["OK","` + sampleID + `",true,""]`, nostr.RelayMessage{Type: "OK"}},
		{`["AUTH","a challenge"]`, nostr.RelayMessage{Type: "AUTH"}},
	}
	for _, test := range tests {
		got, err := nostr.ParseRelayMessage([]byte(test.raw))
		if err != nil {
			t.Errorf("%s: %v", test.raw, err)
			continue
		}
		if !reflect.DeepEqual(got, test.want) {
			t.Errorf("%s:\n got %#v\nwant %#v", test.raw, got, test.want)
		}
	}
}

func TestParseRelayMessageIsStrict(t *testing.T) {
	tests := []struct {
		name string
		raw  string
		want strict.Errors
	}{
		{"an object", `{"EOSE":"feed"}`, strict.Errors{{Path: "$", Problem: strict.WrongType}}},
		{"an empty array", `[]`, strict.Errors{{Path: "$", Problem: nostr.NotAMessage}}},
		{"a label that isn't text", `[1,"feed"]`, strict.Errors{{Path: "$[0]", Problem: strict.WrongType}}},
		{"an EOSE with no subscription", `["EOSE"]`, strict.Errors{{Path: "$", Problem: nostr.NotAMessage}}},
		{"an EOSE with more", `["EOSE","feed",1]`, strict.Errors{{Path: "$", Problem: nostr.NotAMessage}}},
		{"an EVENT with no event", `["EVENT","feed"]`, strict.Errors{{Path: "$", Problem: nostr.NotAMessage}}},
		{"a subscription that isn't text", `["EOSE",7]`, strict.Errors{{Path: "$[1]", Problem: strict.WrongType}}},
		{"an empty subscription", `["EOSE",""]`, strict.Errors{{Path: "$[1]", Problem: nostr.NotASubscription}}},
		{"an event ParseEvent refuses", `["EVENT","feed",` + edited(`"kind":1`, `"kind":70000`) + `]`,
			strict.Errors{{Path: "$[2].kind", Problem: nostr.OutOfRange}}},
		{"an event with a key twice", `["EVENT","feed",` + edited(`"kind":1`, `"kind":1,"kind":2`) + `]`,
			strict.Errors{{Path: "$[2].kind", Problem: strict.DuplicateKey}}},
		{"a CLOSED's text that isn't text", `["CLOSED","feed",null]`,
			strict.Errors{{Path: "$[2]", Problem: strict.WrongType}}},
		{"a NOTICE with no text", `["NOTICE"]`, strict.Errors{{Path: "$", Problem: nostr.NotAMessage}}},
		{"data after the message", `["EOSE","feed"] []`, strict.Errors{{Path: "$", Problem: strict.TrailingData}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, err := nostr.ParseRelayMessage([]byte(test.raw))
			var refusals strict.Errors
			if !errors.As(err, &refusals) || !slices.Equal(refusals, test.want) {
				t.Errorf("got %#v, %v\nwant %v", got, err, test.want)
			}
		})
	}
}
