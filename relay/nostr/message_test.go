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
		{`["OK","` + sampleID + `",true,""]`, nostr.RelayMessage{Type: nostr.MessageOK, EventID: sampleID,
			Accepted: true}},
		{`["OK","` + sampleID + `",false,"blocked: not on this relay [kinds]"]`, nostr.RelayMessage{
			Type: nostr.MessageOK, EventID: sampleID, Text: "blocked: not on this relay [kinds]"}},
		{`["AUTH","a challenge"]`, nostr.RelayMessage{Type: nostr.MessageChallenge, Challenge: "a challenge"}},
		// A message of another label is given by its label alone, for the client to take or leave.
		{`["COUNT","feed",{"count":5}]`, nostr.RelayMessage{Type: "COUNT"}},
	}
	for _, test := range tests {
		testkit.CheckSeeds(t, "FuzzParseRelayMessage", []byte(test.raw))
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
		{"an OK with no text", `["OK","` + sampleID + `",true]`, strict.Errors{{Path: "$", Problem: nostr.NotAMessage}}},
		{"an OK about no event ID", `["OK","feed",true,""]`,
			strict.Errors{{Path: "$[1]", Problem: nostr.NotLowercaseHex}}},
		{"an OK whose answer isn't true or false", `["OK","` + sampleID + `","true",""]`,
			strict.Errors{{Path: "$[2]", Problem: strict.WrongType}}},
		{"an OK's text that isn't text", `["OK","` + sampleID + `",false,null]`,
			strict.Errors{{Path: "$[3]", Problem: strict.WrongType}}},
		{"an AUTH with no challenge", `["AUTH"]`, strict.Errors{{Path: "$", Problem: nostr.NotAMessage}}},
		{"an AUTH whose challenge isn't text", `["AUTH",7]`, strict.Errors{{Path: "$[1]", Problem: strict.WrongType}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParseRelayMessage", []byte(test.raw))
			got, err := nostr.ParseRelayMessage([]byte(test.raw))
			var refusals strict.Errors
			if !errors.As(err, &refusals) || !slices.Equal(refusals, test.want) {
				t.Errorf("got %#v, %v\nwant %v", got, err, test.want)
			}
		})
	}
}

func TestParseRelayMessageStoredGivesAnEventAsTheRelaySentIt(t *testing.T) {
	// The event as a relay may have stored it: its keys in another order, spaces between them, and an escape where
	// MarshalJSON writes the letter. ParseEvent reads it as cleanEvent.
	stored := `{ "sig": "` + sampleSig + `", "content": "h\u0065llo", "kind": 1, "created_at": 1700000000,` +
		` "tags": [["p", "` + samplePubKey + `"], ["t", "go"]], "pubkey": "` + samplePubKey + `", "id": "` + sampleID +
		`" }`
	tests := []struct {
		name string
		raw  string
		want string // the event's bytes ParseRelayMessageStored gives, or "" for none
	}{
		{"an event", `[ "EVENT", "feed", ` + stored + ` ]`, stored},
		{"an event written as MarshalJSON writes it", `["EVENT","feed",` + cleanEvent + `]`, cleanEvent},
		{"an end of stored events", `["EOSE","feed"]`, ""},
		{"a closed subscription", `["CLOSED","feed","error: shutting down"]`, ""},
		{"a notice", `["NOTICE","hello"]`, ""},
		{"an OK", `["OK","` + sampleID + `",true,""]`, ""},
		{"a challenge", `["AUTH","challenge"]`, ""},
		{"another label", `["COUNT","feed",{"count":3}]`, ""},
		{"an event with a subscription over 64 bytes", `["EVENT","` + strings.Repeat("s", 65) + `",` + stored + `]`,
			""},
		{"an event with no sig", `["EVENT","feed",` + edited(`,"sig":"`+sampleSig+`"`, "") + `]`, ""},
		{"an event that isn't an object", `["EVENT","feed","` + sampleID + `"]`, ""},
		{"no array", `{"EVENT":"feed"}`, ""},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, event, err := nostr.ParseRelayMessageStored([]byte(test.raw))
			want, wantErr := nostr.ParseRelayMessage([]byte(test.raw))
			if !reflect.DeepEqual(got, want) || !reflect.DeepEqual(err, wantErr) {
				t.Errorf("got %#v, %v\nwant %#v, %v, as ParseRelayMessage reads it", got, err, want, wantErr)
			}
			if string(event) != test.want || (test.want == "") != (event == nil) {
				t.Errorf("the event's bytes:\n got %q\nwant %q", event, test.want)
			}
		})
	}
	clean, err := nostr.ParseEvent([]byte(cleanEvent))
	if err != nil {
		t.Fatalf("ParseEvent: %v", err)
	}
	if got, _, _ := nostr.ParseRelayMessageStored([]byte(`["EVENT","feed",` + stored + `]`)); !reflect.DeepEqual(
		got.Event, clean) {
		t.Errorf("the event read:\n got %#v\nwant %#v", got.Event, clean)
	}
}

func TestParseRelayMessageStoredKeepsNoBufferOfItsCaller(t *testing.T) {
	raw := []byte(`["EVENT","feed",` + cleanEvent + `]`)
	_, event, err := nostr.ParseRelayMessageStored(raw)
	if err != nil {
		t.Fatalf("ParseRelayMessageStored: %v", err)
	}
	for at := range raw {
		raw[at] = ' ' // a reader fills its buffer with the next line
	}
	if string(event) != cleanEvent {
		t.Errorf("the event's bytes changed with the caller's buffer:\n got %q\nwant %q", event, cleanEvent)
	}
}

func TestAClientsEventAndLoginAreWrittenAsNIP01AndNIP42GiveThem(t *testing.T) {
	event, err := nostr.ParseEvent([]byte(cleanEvent))
	if err != nil {
		t.Fatal(err)
	}
	published, err := nostr.EventMessage(event)
	if err != nil {
		t.Fatalf("EventMessage: %v", err)
	}
	if want := `["EVENT",` + cleanEvent + `]`; string(published) != want {
		t.Errorf("EventMessage:\n got %s\nwant %s", published, want)
	}
	login, err := nostr.LoginMessage(event)
	if err != nil {
		t.Fatalf("LoginMessage: %v", err)
	}
	if want := `["AUTH",` + cleanEvent + `]`; string(login) != want {
		t.Errorf("LoginMessage:\n got %s\nwant %s", login, want)
	}

	unread := event
	unread.ID = "feed"
	for name, write := range map[string]func(nostr.Event) ([]byte, error){
		"EventMessage": nostr.EventMessage, "LoginMessage": nostr.LoginMessage} {
		written, err := write(unread)
		var refusals strict.Errors
		want := strict.Errors{{Path: "$.id", Problem: nostr.NotLowercaseHex}}
		if !errors.As(err, &refusals) || !slices.Equal(refusals, want) {
			t.Errorf("%s of an event no relay reads: got %s, %v; want %v", name, written, err, want)
		}
	}
}

func TestALoginEventIsNIP42s(t *testing.T) {
	got := nostr.LoginEvent("wss://relay.example.org/", "a challenge", 1700000000)
	want := nostr.Event{Kind: nostr.LoginKind, CreatedAt: 1700000000,
		Tags: [][]string{{"relay", "wss://relay.example.org/"}, {"challenge", "a challenge"}}}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("got %#v\nwant %#v", got, want)
	}
	if nostr.LoginKind != 22242 {
		t.Errorf("LoginKind is %d, NIP-42 gives 22242", nostr.LoginKind)
	}
}
