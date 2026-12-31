package plugin_test

import (
	"bytes"
	"context"
	"errors"
	"net/netip"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/plugin"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// signed is an event alice signed, and its JSON as a relay sends it.
func signed(t *testing.T) (nostr.Event, []byte) {
	t.Helper()
	event, err := nostrtest.NewSigner("alice").Sign(context.Background(), nostr.Event{CreatedAt: 1_700_000_000,
		Kind: 1, Tags: [][]string{{"t", "news"}}, Content: "hello"})
	if err != nil {
		t.Fatal(err)
	}
	raw, err := event.MarshalJSON()
	if err != nil {
		t.Fatal(err)
	}
	return event, raw
}

// withEvent is a line with EVENT in its text replaced by raw.
func withEvent(line string, raw []byte) []byte {
	return []byte(strings.Replace(line, "EVENT", string(raw), 1))
}

// spaced is an event's JSON with a space after each comma and colon, as a relay might write it.
func spaced(raw []byte) []byte {
	return []byte(strings.NewReplacer(`,"`, `, "`, `":`, `": `).Replace(string(raw)))
}

func TestParseRequest(t *testing.T) {
	event, raw := signed(t)
	bob := nostrtest.NewSigner("bob").PublicKey()
	received := time.Unix(1_700_000_005, 0).UTC()
	tests := []struct {
		name    string
		line    string
		raw     []byte // the event's JSON, as the line gives it; nil for raw
		source  policy.SourceType
		address string // the client's address; empty for none
		authed  string
	}{
		{"a client over IPv4", `{"type":"new","event":EVENT,"receivedAt":1700000005,"sourceType":"IP4",` +
			`"sourceInfo":"192.0.2.9","authed":""}`, nil, policy.SourceIPv4, "192.0.2.9", ""},
		{"a client over IPv6, with no authed", `{"type":"new","event":EVENT,"receivedAt":1700000005,` +
			`"sourceType":"IP6","sourceInfo":"2001:db8::1"}`, nil, policy.SourceIPv6, "2001:db8::1", ""},
		{"a client over IPv4, with a null authed", `{"type":"new","event":EVENT,"receivedAt":1700000005,` +
			`"sourceType":"IP4","sourceInfo":"192.0.2.9","authed":null}`, nil, policy.SourceIPv4, "192.0.2.9", ""},
		{"a client that proved its key", `{"type":"new","event":EVENT,"receivedAt":1700000005,"sourceType":"IP4",` +
			`"sourceInfo":"192.0.2.9","authed":"` + bob + `"}`, nil, policy.SourceIPv4, "192.0.2.9", bob},
		{"an import", `{"type":"new","event":EVENT,"receivedAt":1700000005,"sourceType":"Import",` +
			`"sourceInfo":"","authed":""}`, nil, policy.SourceImport, "", ""},
		{"a stream", `{"type":"new","event":EVENT,"receivedAt":1700000005,"sourceType":"Stream",` +
			`"sourceInfo":"wss://relay.example.org","authed":""}`, nil, policy.SourceStream, "", ""},
		{"a sync", `{"type":"new","event":EVENT,"receivedAt":1700000005,"sourceType":"Sync",` +
			`"sourceInfo":"wss://relay.example.org","authed":""}`, nil, policy.SourceSync, "", ""},
		{"keys in another order, spaces, and a newline at the end", "{ \"sourceInfo\": \"192.0.2.9\", " +
			"\"authed\": \"\", \"sourceType\": \"IP4\", \"receivedAt\": 1700000005, \"type\": \"new\", " +
			"\"event\": EVENT }\n", spaced(raw), policy.SourceIPv4, "192.0.2.9", ""},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			given := raw
			if test.raw != nil {
				given = test.raw
			}
			testkit.CheckSeeds(t, "FuzzRequestLine", withEvent(test.line, given))
			got, err := plugin.ParseRequest(withEvent(test.line, given))
			if err != nil {
				t.Fatal(err)
			}
			var address netip.Addr
			if test.address != "" {
				address = netip.MustParseAddr(test.address)
			}
			if got.Event.ID != event.ID || got.Event.Content != event.Content || got.Event.Sig != event.Sig ||
				!slices.EqualFunc(got.Event.Tags, event.Tags, slices.Equal) {
				t.Errorf("event %+v, want %+v", got.Event, event)
			}
			if !bytes.Equal(got.Raw, given) {
				t.Errorf("raw %q, want %q", got.Raw, given)
			}
			if !got.Received.Equal(received) || got.Received.Location() != time.UTC {
				t.Errorf("received %v, want %v", got.Received, received)
			}
			if got.Source != test.source || got.Address != address || got.Authed != test.authed {
				t.Errorf("source %q, address %v, authed %q; want %q, %v, %q", got.Source, got.Address, got.Authed,
					test.source, address, test.authed)
			}
		})
	}
}

func TestParseRequestRefuses(t *testing.T) {
	_, raw := signed(t)
	const rest = `"receivedAt":1700000005,"sourceType":"IP4","sourceInfo":"192.0.2.9","authed":""}`
	tests := []struct {
		name string
		line string
		want strict.Errors
	}{
		{"an unknown sourceType", `{"type":"new","event":EVENT,"receivedAt":1700000005,"sourceType":"IP5",` +
			`"sourceInfo":"192.0.2.9","authed":""}`,
			strict.Errors{{Path: "$.sourceType", Problem: plugin.UnknownSource}}},
		{"a sourceType in another case", `{"type":"new","event":EVENT,"receivedAt":1700000005,"sourceType":"ip4",` +
			`"sourceInfo":"192.0.2.9","authed":""}`,
			strict.Errors{{Path: "$.sourceType", Problem: plugin.UnknownSource}}},
		{"a type other than new", `{"type":"old","event":EVENT,` + rest,
			strict.Errors{{Path: "$.type", Problem: plugin.UnknownType}}},
		{"a request of another type, with keys of its own", `{"type":"lookup","query":{"kinds":[1]},"limit":5}`,
			strict.Errors{{Path: "$.type", Problem: plugin.UnknownType}}},
		{"a request of another type, whose values a new request couldn't give", `{"type":"old","event":EVENT,` +
			`"receivedAt":-1,"sourceType":"IP5","sourceInfo":"192.0.2.9","authed":"ABC"}`,
			strict.Errors{{Path: "$.type", Problem: plugin.UnknownType}}},
		{"another type's key in another case, which names no type", `{"Type":"lookup","query":1}`,
			strict.Errors{{Path: "$.Type", Problem: strict.KeyInAnotherCase}, {Path: "$.query",
				Problem: strict.UnknownKey}}},
		{"another type given twice, which can be read two ways", `{"type":"lookup","type":"lookup","query":1}`,
			strict.Errors{{Path: "$.type", Problem: strict.DuplicateKey}, {Path: "$.query",
				Problem: strict.UnknownKey}}},
		{"a type that isn't text, with keys of another", `{"type":7,"query":1}`,
			strict.Errors{{Path: "$.type", Problem: strict.WrongType}, {Path: "$.query",
				Problem: strict.UnknownKey}}},
		{"a null type, with keys of another", `{"type":null,"query":1}`,
			strict.Errors{{Path: "$.query", Problem: strict.UnknownKey}}},
		{"no type", `{"event":EVENT,` + rest, strict.Errors{{Path: "$.type", Problem: nostr.NoValue}}},
		{"no event", `{"type":"new",` + rest, strict.Errors{{Path: "$.event", Problem: nostr.NoValue}}},
		{"a null event", `{"type":"new","event":null,` + rest,
			strict.Errors{{Path: "$.event", Problem: nostr.NoValue}}},
		{"an event that isn't one", `{"type":"new","event":{"kind":1},` + rest, strict.Errors{
			{Path: "$.event.id", Problem: nostr.NoValue}, {Path: "$.event.pubkey", Problem: nostr.NoValue},
			{Path: "$.event.created_at", Problem: nostr.NoValue}, {Path: "$.event.tags", Problem: nostr.NoValue},
			{Path: "$.event.content", Problem: nostr.NoValue}, {Path: "$.event.sig", Problem: nostr.NoValue}}},
		{"no receivedAt", `{"type":"new","event":EVENT,"sourceType":"IP4","sourceInfo":"192.0.2.9","authed":""}`,
			strict.Errors{{Path: "$.receivedAt", Problem: nostr.NoValue}}},
		{"a receivedAt with a fraction", `{"type":"new","event":EVENT,"receivedAt":1700000005.5,"sourceType":"IP4",` +
			`"sourceInfo":"192.0.2.9","authed":""}`, strict.Errors{{Path: "$.receivedAt", Problem: strict.BadNumber}}},
		{"a receivedAt before 1970", `{"type":"new","event":EVENT,"receivedAt":-1,"sourceType":"IP4",` +
			`"sourceInfo":"192.0.2.9","authed":""}`, strict.Errors{{Path: "$.receivedAt", Problem: nostr.OutOfRange}}},
		{"a receivedAt as text", `{"type":"new","event":EVENT,"receivedAt":"1700000005","sourceType":"IP4",` +
			`"sourceInfo":"192.0.2.9","authed":""}`, strict.Errors{{Path: "$.receivedAt", Problem: strict.WrongType}}},
		{"no sourceType", `{"type":"new","event":EVENT,"receivedAt":1700000005,"sourceInfo":"192.0.2.9"}`,
			strict.Errors{{Path: "$.sourceType", Problem: nostr.NoValue}}},
		{"no sourceInfo", `{"type":"new","event":EVENT,"receivedAt":1700000005,"sourceType":"IP4"}`,
			strict.Errors{{Path: "$.sourceInfo", Problem: nostr.NoValue}}},
		{"an IPv6 address over IPv4", `{"type":"new","event":EVENT,"receivedAt":1700000005,"sourceType":"IP4",` +
			`"sourceInfo":"2001:db8::1"}`, strict.Errors{{Path: "$.sourceInfo", Problem: plugin.NotClientAddress}}},
		{"an IPv4 address over IPv6", `{"type":"new","event":EVENT,"receivedAt":1700000005,"sourceType":"IP6",` +
			`"sourceInfo":"192.0.2.9"}`, strict.Errors{{Path: "$.sourceInfo", Problem: plugin.NotClientAddress}}},
		{"an IPv6 address with a zone", `{"type":"new","event":EVENT,"receivedAt":1700000005,"sourceType":"IP6",` +
			`"sourceInfo":"fe80::1%en0"}`, strict.Errors{{Path: "$.sourceInfo", Problem: plugin.NotClientAddress}}},
		{"a client with no address", `{"type":"new","event":EVENT,"receivedAt":1700000005,"sourceType":"IP4",` +
			`"sourceInfo":""}`, strict.Errors{{Path: "$.sourceInfo", Problem: plugin.NotClientAddress}}},
		{"an authed that isn't a key", `{"type":"new","event":EVENT,"receivedAt":1700000005,"sourceType":"IP4",` +
			`"sourceInfo":"192.0.2.9","authed":"ABC"}`,
			strict.Errors{{Path: "$.authed", Problem: nostr.NotLowercaseHex}}},
		{"an unknown key", `{"type":"new","event":EVENT,"extra":1,` + rest,
			strict.Errors{{Path: "$.extra", Problem: strict.UnknownKey}}},
		{"a key in another case", `{"type":"new","event":EVENT,"SourceType":"IP4",` + rest,
			strict.Errors{{Path: "$.SourceType", Problem: strict.KeyInAnotherCase}}},
		{"a key given twice", `{"type":"new","type":"new","event":EVENT,` + rest,
			strict.Errors{{Path: "$.type", Problem: strict.DuplicateKey}}},
		{"every fault of its values at once", `{"type":"new","event":EVENT,"receivedAt":-1,"sourceType":"IP5",` +
			`"sourceInfo":"192.0.2.9","authed":"ABC"}`, strict.Errors{{Path: "$.receivedAt", Problem: nostr.OutOfRange},
			{Path: "$.sourceType", Problem: plugin.UnknownSource}, {Path: "$.authed", Problem: nostr.NotLowercaseHex}}},
		{"a line that isn't JSON", `{"type":"new","event":EVENT,`, strict.Errors{{Path: "$", Problem: strict.Syntax}}},
		{"an empty line", "", strict.Errors{{Path: "$", Problem: strict.Syntax}}},
		{"two requests on one line", `{"type":"new","event":EVENT,` + rest + `{}`,
			strict.Errors{{Path: "$", Problem: strict.TrailingData}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzRequestLine", withEvent(test.line, raw))
			got, err := plugin.ParseRequest(withEvent(test.line, raw))
			refusals, isErrors := errors.AsType[strict.Errors](err)
			if !isErrors || !slices.Equal(refusals, test.want) {
				t.Fatalf("got %v (%T)\nwant %v", err, err, test.want)
			}
			if got.Event.ID != "" || got.Raw != nil || got.Source != "" {
				t.Errorf("refused, but gave %+v", got)
			}
		})
	}
}

func TestEventID(t *testing.T) {
	event, raw := signed(t)
	tests := []struct {
		name, line, want string
	}{
		{"a request ParseRequest reads", `{"type":"new","event":EVENT,"receivedAt":1700000005,"sourceType":"IP4",` +
			`"sourceInfo":"192.0.2.9","authed":""}`, event.ID},
		{"a request it refuses for its source", `{"type":"new","event":EVENT,"receivedAt":1700000005,` +
			`"sourceType":"IP5","sourceInfo":"192.0.2.9","authed":""}`, event.ID},
		{"a request it refuses for a key it doesn't know", `{"type":"new","event":EVENT,"extra":1}`, event.ID},
		{"an event it refuses, whose ID reads", `{"type":"new","event":{"id":"` + event.ID + `","kind":-1}}`,
			event.ID},
		{"a line that isn't JSON", `{"type":"new","event":EVENT`, ""},
		{"an ID that isn't one", `{"type":"new","event":{"id":"ABC"}}`, ""},
		{"an ID in capitals", `{"type":"new","event":{"id":"` + strings.ToUpper(event.ID) + `"}}`, ""},
		{"an ID that isn't text", `{"type":"new","event":{"id":7}}`, ""},
		{"an event that isn't an object", `{"type":"new","event":"text"}`, ""},
		{"no event", `{"type":"new"}`, ""},
		{"a line that isn't an object", `[1,2]`, ""},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzRequestLine", withEvent(test.line, raw))
			if got := plugin.EventID(withEvent(test.line, raw)); got != test.want {
				t.Errorf("got %q, want %q", got, test.want)
			}
		})
	}
}
