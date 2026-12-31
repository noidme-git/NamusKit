package nostr_test

import (
	"errors"
	"reflect"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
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
		testkit.CheckSeeds(t, "FuzzParseClientMessage", []byte(test.raw))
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
			testkit.CheckSeeds(t, "FuzzParseClientMessage", []byte(test.raw))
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

// storedEvent is cleanEvent as a relay may have stored it: its keys in another order, spaces between them, and its
// content escaped where it needn't be. A relay sends it as it is.
const storedEvent = `{ "kind": 1, "content": "h\u0065llo", "created_at": 1700000000, "id": "` + sampleID +
	`", "pubkey": "` + samplePubKey + `", "sig": "` + sampleSig + `", "tags": [["p", "` + samplePubKey +
	`"], ["t", "go"]] }`

func TestARelaysMessagesAreWrittenAsNIP01AndNIP45GiveThem(t *testing.T) {
	readOnly := nostr.Reason{Code: nostr.CodeBlocked, Words: "this relay is read-only", Rule: "search.read-only"}
	tests := []struct {
		name  string
		write func() ([]byte, error)
		want  string
	}{
		{"a stored event, byte for byte", func() ([]byte, error) {
			return nostr.StoredEventMessage("feed", []byte(storedEvent))
		}, `["EVENT","feed",` + storedEvent + `]`},
		{"the end of the stored events", func() ([]byte, error) { return nostr.EndOfStoredMessage(`a "sub"`) },
			`["EOSE","a \"sub\""]`},
		{"a closed subscription", func() ([]byte, error) {
			return nostr.ClosedMessage("feed", nostr.Reason{Code: nostr.CodeInvalid,
				Words: "a filter that doesn't read", Rule: "search.filter"})
		}, `["CLOSED","feed","invalid: a filter that doesn't read [search.filter]"]`},
		{"a notice", func() ([]byte, error) {
			return nostr.NoticeMessage(nostr.Reason{Code: nostr.CodeInvalid, Words: "a message that doesn't read"})
		}, `["NOTICE","invalid: a message that doesn't read"]`},
		{"a refused event", func() ([]byte, error) { return nostr.OKMessage(sampleID, false, readOnly) },
			`["OK","` + sampleID + `",false,"blocked: this relay is read-only [search.read-only]"]`},
		{"an accepted event with no reason", func() ([]byte, error) {
			return nostr.OKMessage(sampleID, true, nostr.Reason{})
		}, `["OK","` + sampleID + `",true,""]`},
		{"a count", func() ([]byte, error) { return nostr.CountResultMessage("listings", 42) },
			`["COUNT","listings",{"count":42}]`},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			written, err := test.write()
			if err != nil {
				t.Fatal(err)
			}
			if string(written) != test.want {
				t.Errorf("\n got %s\nwant %s", written, test.want)
			}
		})
	}
}

// What a relay writes, a strict client reads back as it was given: the stored event as ParseEvent reads its bytes.
func TestAStrictClientReadsWhatARelayWrites(t *testing.T) {
	event, err := nostr.ParseEvent([]byte(storedEvent))
	if err != nil {
		t.Fatal(err)
	}
	reason := nostr.Reason{Code: nostr.CodeRestricted, Words: "too costly a search", Rule: "search.cost"}
	tests := []struct {
		name  string
		write func() ([]byte, error)
		want  nostr.RelayMessage
	}{
		{"an event", func() ([]byte, error) { return nostr.StoredEventMessage("feed", []byte(storedEvent)) },
			nostr.RelayMessage{Type: nostr.MessageEvent, Subscription: "feed", Event: event}},
		{"an end of stored events", func() ([]byte, error) { return nostr.EndOfStoredMessage("feed") },
			nostr.RelayMessage{Type: nostr.MessageEndOfStored, Subscription: "feed"}},
		{"a closed", func() ([]byte, error) { return nostr.ClosedMessage("feed", reason) },
			nostr.RelayMessage{Type: nostr.MessageClosed, Subscription: "feed", Text: reason.String()}},
		{"a notice", func() ([]byte, error) { return nostr.NoticeMessage(reason) },
			nostr.RelayMessage{Type: nostr.MessageNotice, Text: reason.String()}},
		{"an OK", func() ([]byte, error) { return nostr.OKMessage(sampleID, false, reason) },
			nostr.RelayMessage{Type: nostr.MessageOK, EventID: sampleID, Text: reason.String()}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			written, err := test.write()
			if err != nil {
				t.Fatal(err)
			}
			got, err := nostr.ParseRelayMessage(written)
			if err != nil {
				t.Fatalf("%s: %v", written, err)
			}
			if !reflect.DeepEqual(got, test.want) {
				t.Errorf("\n got %#v\nwant %#v", got, test.want)
			}
		})
	}
}

func TestARelaysMessagesAreRefusedWhenNoClientReadsThem(t *testing.T) {
	long := strings.Repeat("s", 65)
	valid := nostr.Reason{Code: nostr.CodeInvalid, Words: "a filter that doesn't read"}
	tests := []struct {
		name  string
		write func() ([]byte, error)
		want  error
	}{
		{"an event for an empty subscription", func() ([]byte, error) {
			return nostr.StoredEventMessage("", []byte(storedEvent))
		}, nostr.NotASubscription},
		{"no stored event", func() ([]byte, error) { return nostr.StoredEventMessage("feed", nil) }, strict.Syntax},
		{"a stored event cut short", func() ([]byte, error) {
			return nostr.StoredEventMessage("feed", []byte(storedEvent[:40]))
		}, strict.Syntax},
		// Bytes that would close the EVENT and add a message of their own aren't one JSON value.
		{"stored bytes that add a message", func() ([]byte, error) {
			return nostr.StoredEventMessage("feed", []byte(`{}],["NOTICE","x"`))
		}, strict.Syntax},
		{"a stored value that isn't an object", func() ([]byte, error) {
			return nostr.StoredEventMessage("feed", []byte(`["EVENT"]`))
		}, strict.WrongType},
		{"an end of a subscription over 64 bytes", func() ([]byte, error) { return nostr.EndOfStoredMessage(long) },
			nostr.NotASubscription},
		{"a closed with no reason", func() ([]byte, error) { return nostr.ClosedMessage("feed", nostr.Reason{}) },
			nostr.NotAReason},
		{"a closed whose words are two lines", func() ([]byte, error) {
			return nostr.ClosedMessage("feed", nostr.Reason{Code: nostr.CodeInvalid, Words: "two\nlines"})
		}, nostr.NotAReason},
		{"a closed of an empty subscription", func() ([]byte, error) { return nostr.ClosedMessage("", valid) },
			nostr.NotASubscription},
		{"a notice with an unknown code", func() ([]byte, error) {
			return nostr.NoticeMessage(nostr.Reason{Code: "nope", Words: "a message that doesn't read"})
		}, nostr.NotAReason},
		{"an OK for an ID that isn't one", func() ([]byte, error) { return nostr.OKMessage("abc", false, valid) },
			nostr.NotLowercaseHex},
		{"a refusal with no reason", func() ([]byte, error) {
			return nostr.OKMessage(sampleID, false, nostr.Reason{})
		}, nostr.NotAReason},
		{"an acceptance with a reason that isn't one", func() ([]byte, error) {
			return nostr.OKMessage(sampleID, true, nostr.Reason{Words: "no code"})
		}, nostr.NotAReason},
		{"a count below zero", func() ([]byte, error) { return nostr.CountResultMessage("listings", -1) },
			nostr.OutOfRange},
		{"a count of an empty subscription", func() ([]byte, error) { return nostr.CountResultMessage("", 1) },
			nostr.NotASubscription},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			written, err := test.write()
			if err == nil {
				t.Fatalf("wrote %s, want a refusal", written)
			}
			if !errors.Is(err, test.want) {
				t.Errorf("got %v, want %v", err, test.want)
			}
		})
	}
}
