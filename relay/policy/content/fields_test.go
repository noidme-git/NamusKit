package content_test

import (
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
)

// TestTheRuleReadsTheFieldsItsOptionsName: of a listing, the standard rule reads its content and the first value of
// each title and summary tag, each a field named for what it is, and nothing else: not another tag, nor a tag's later
// values. It has no opinion on an event of a kind it reads nothing of.
func TestTheRuleReadsTheFieldsItsOptionsName(t *testing.T) {
	const atSummary = "reject invalid: contact details aren't allowed [content.contact@summary]"
	tests := []struct {
		name  string
		event nostr.Event
		want  string
	}{
		{"a number in the content", listing("a", "lamp", "call 1234 5678"), "reject " + refusedContact},
		{"one in the title", listing("a", "call 1234 5678", "a lamp"),
			"reject invalid: contact details aren't allowed [content.contact@title]"},
		{"one in a summary", listing("a", "lamp", "a lamp", []string{"summary", "call 1234 5678"}), atSummary},
		{"one in a second summary", listing("a", "lamp", "a lamp", []string{"summary", "brass"},
			[]string{"summary", "call 1234 5678"}), atSummary},
		{"one in a tag the rule doesn't read", listing("a", "lamp", "a lamp", []string{"location", "1234 5678"}),
			"accept"},
		{"one in a summary's second value", listing("a", "lamp", "a lamp", []string{"summary", "brass", "1234 5678"}),
			"accept"},
		{"a summary with no value", listing("a", "lamp", "a lamp", []string{"summary"}), "accept"},
		{"one in an event of a kind the rule doesn't read", nostr.Event{CreatedAt: noon.Unix(), Kind: 7,
			Tags: [][]string{}, Content: "call 1234 5678"}, "accept"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			c := chainOf(t, new(inbox).open, rule(standard))
			if got := answer(decide(c, &policytest.Facts{}, seeded(t, alice.Input(test.event, noon)))); got != test.want {
				t.Errorf("got %q, want %q", got, test.want)
			}
		})
	}
}

// TestJoinedFieldsAreReadAsOneText: a number split between a listing's description and its title, in fields the rule
// joins, is found, and refused at the first field it's in; the rule reads the content first, then the tags in the
// order its options list them. For the kinds whose fields it doesn't join, each field is read alone, so the halves are
// two short numbers, and nothing.
func TestJoinedFieldsAreReadAsOneText(t *testing.T) {
	options := `{"screen": "@lists/screen.json", "fields": [
	    {"kinds": [30402], "content": true, "tags": ["title"], "join": true},
	    {"kinds": [30403], "content": true, "tags": ["title"]}
	  ], "on": [{"classes": ["contact"], "action": "reject", "words": "contact details aren't allowed"}]}`
	split := listing("a", "5678, ask for zorb", "a lamp, call 1234")
	draft := split
	draft.Kind = 30403
	for _, test := range []struct {
		event nostr.Event
		want  string
	}{
		{split, "reject " + refusedContact},
		{draft, "accept"},
	} {
		c := chainOf(t, nil, rule(options))
		if got := answer(decide(c, &policytest.Facts{}, seeded(t, alice.Input(test.event, noon)))); got != test.want {
			t.Errorf("kind %d: got %q, want %q", test.event.Kind, got, test.want)
		}
	}
}
