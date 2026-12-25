package nostr_test

import (
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

func TestKindClasses(t *testing.T) {
	tests := []struct {
		kind nostr.Kind
		want nostr.KindClass
	}{
		{0, nostr.Replaceable},
		{1, nostr.Regular},
		{2, nostr.Regular},
		{3, nostr.Replaceable},
		{4, nostr.Regular},
		{44, nostr.Regular},
		{45, nostr.Regular},
		{999, nostr.Regular},
		{1000, nostr.Regular},
		{9999, nostr.Regular},
		{10000, nostr.Replaceable},
		{19999, nostr.Replaceable},
		{20000, nostr.Ephemeral},
		{29999, nostr.Ephemeral},
		{30000, nostr.Addressable},
		{39999, nostr.Addressable},
		{40000, nostr.Regular},
		{65535, nostr.Regular},
	}
	for _, test := range tests {
		if got := test.kind.Class(); got != test.want {
			t.Errorf("kind %d: class %v, want %v", test.kind, got, test.want)
		}
	}
}

func TestAddressRoundTrips(t *testing.T) {
	tests := []struct {
		name string
		text string
		want nostr.Address
	}{
		{"a 57-character d, which makes 128 bytes", "30402:" + samplePubKey + ":" + strings.Repeat("x", 57),
			nostr.Address{Kind: 30402, PubKey: samplePubKey, Identifier: strings.Repeat("x", 57)}},
		{"a d holding colons", "30023:" + samplePubKey + ":a:b::c:",
			nostr.Address{Kind: 30023, PubKey: samplePubKey, Identifier: "a:b::c:"}},
		{"an empty d", "30023:" + samplePubKey + ":",
			nostr.Address{Kind: 30023, PubKey: samplePubKey}},
		{"a d beyond ASCII", "30023:" + samplePubKey + ":\u0928\u092e\u0938\u094d\u0924\u0947",
			nostr.Address{Kind: 30023, PubKey: samplePubKey, Identifier: "\u0928\u092e\u0938\u094d\u0924\u0947"}},
		{"a replaceable kind, which has no d", "10000:" + samplePubKey + ":",
			nostr.Address{Kind: 10000, PubKey: samplePubKey}},
		{"kind 0", "0:" + samplePubKey + ":",
			nostr.Address{Kind: 0, PubKey: samplePubKey}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParseAddress", []byte(test.text))
			got, err := nostr.ParseAddress(test.text)
			if err != nil {
				t.Fatalf("ParseAddress: %v", err)
			}
			if got != test.want {
				t.Errorf("ParseAddress: got %#v, want %#v", got, test.want)
			}
			if text := got.String(); text != test.text {
				t.Errorf("String: got %q, want %q", text, test.text)
			}
		})
	}
	if long := (nostr.Address{Kind: 30402, PubKey: samplePubKey, Identifier: strings.Repeat("x", 57)}).String(); len(long) != 128 {
		t.Errorf("a 57-character d: %d bytes, want 128", len(long))
	}
}

func TestParseAddressRefuses(t *testing.T) {
	tests := []struct {
		name string
		text string
		want error
	}{
		{"nothing", "", nostr.NotAnAddress},
		{"no d's colon", "30023:" + samplePubKey, nostr.NotAnAddress},
		{"no key", "30023::x", nostr.NotAnAddress},
		{"a key in uppercase", "30023:" + strings.ToUpper(samplePubKey) + ":x", nostr.NotAnAddress},
		{"a key two digits short", "30023:" + samplePubKey[2:] + ":x", nostr.NotAnAddress},
		{"no kind", ":" + samplePubKey + ":x", nostr.NotAnAddress},
		{"a kind with a leading zero", "030023:" + samplePubKey + ":x", nostr.NotAnAddress},
		{"a kind with a sign", "+30023:" + samplePubKey + ":x", nostr.NotAnAddress},
		{"a kind with a space", " 30023:" + samplePubKey + ":x", nostr.NotAnAddress},
		{"a kind above 65,535", "65536:" + samplePubKey + ":", nostr.NotAnAddress},
		{"a kind past any integer", "99999999999999999999:" + samplePubKey + ":", nostr.NotAnAddress},
		{"a regular kind", "1:" + samplePubKey + ":", nostr.NotAddressable},
		{"an ephemeral kind", "20000:" + samplePubKey + ":", nostr.NotAddressable},
		{"a replaceable kind with a d", "10000:" + samplePubKey + ":x", nostr.NotAddressable},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParseAddress", []byte(test.text))
			if _, err := nostr.ParseAddress(test.text); err != test.want {
				t.Errorf("ParseAddress: got %v, want %v", err, test.want)
			}
		})
	}
}

func TestEventAddress(t *testing.T) {
	event := func(kind nostr.Kind, tags ...[]string) nostr.Event {
		return nostr.Event{PubKey: samplePubKey, Kind: kind, Tags: tags}
	}
	tests := []struct {
		name   string
		event  nostr.Event
		want   nostr.Address
		wantOK bool
	}{
		{"an addressable event's first d", event(30402, []string{"t", "x"}, []string{"d", "bike-1"}, []string{"d", "other"}),
			nostr.Address{Kind: 30402, PubKey: samplePubKey, Identifier: "bike-1"}, true},
		{"an addressable event with no d", event(30402, []string{"t", "x"}),
			nostr.Address{Kind: 30402, PubKey: samplePubKey}, true},
		{"an addressable event whose d has no value", event(30402, []string{"d"}),
			nostr.Address{Kind: 30402, PubKey: samplePubKey}, true},
		{"a d with no value, then one with, as TagValues reads them", event(30402, []string{"d"}, []string{"d", "x"}),
			nostr.Address{Kind: 30402, PubKey: samplePubKey, Identifier: "x"}, true},
		{"a replaceable event, whose d means nothing", event(0, []string{"d", "x"}),
			nostr.Address{Kind: 0, PubKey: samplePubKey}, true},
		{"a regular event", event(1, []string{"d", "x"}), nostr.Address{}, false},
		{"an ephemeral event", event(20000), nostr.Address{}, false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, ok := test.event.Address()
			if got != test.want || ok != test.wantOK {
				t.Errorf("Address: got %#v, %v; want %#v, %v", got, ok, test.want, test.wantOK)
			}
		})
	}
}
