package content_test

import (
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
)

// TestAReservedNameIsRefusedInAProfileFromAKeyThatIsntAnOperators: under the standard rule, a profile (kind 0) whose
// name or display name is a reserved name is refused, at that field, unless one of the operators' keys wrote it; the
// rule reads every value the metadata gives a name, however JSON writes it, under a key in any case, as a reader that
// folds case reads it, and only the values themselves. The exemption is its entry's alone: an operator's profile with
// contact details is refused as any other.
func TestAReservedNameIsRefusedInAProfileFromAKeyThatIsntAnOperators(t *testing.T) {
	const atDisplayName = "invalid: this name is kept for the relay's operators [content.reserved-name@display_name]"
	tests := []struct {
		name     string
		by       policytest.Sender
		metadata string
		want     string
	}{
		{"a reserved name", bob, `{"name": "Support"}`, "reject " + refusedReserved},
		{"a reserved display name", bob, `{"name": "bob", "display_name": "The Help  Desk"}`, "reject " + atDisplayName},
		{"the same, from an operator's key", operator, `{"name": "Support", "display_name": "Help Desk"}`, "accept"},
		{"a reserved name in the about, which isn't a name", bob, `{"name": "bob", "about": "ask support anything"}`,
			"accept"},
		{"a longer word", bob, `{"name": "supporter"}`, "accept"},
		{"one written with an escape", bob, `{"name": "\u0053upport"}`, "reject " + refusedReserved},
		{"one given twice, the second reserved", bob, `{"name": "bob", "name": "support"}`, "reject " + refusedReserved},
		{"one given twice, the first reserved", bob, `{"name": "support", "name": "bob"}`, "reject " + refusedReserved},
		{"one inside another value", bob, `{"name": {"first": "support"}, "website": ["support"]}`, "accept"},
		{"a key in another case, as a reader that folds case takes it", bob, `{"Name": "support"}`,
			"reject " + refusedReserved},
		{"one with a letter that folds to the key's", bob, `{"diſplay_name": "support"}`, "reject " + atDisplayName},
		{"a key that folds to no name the rule reads", bob, `{"named": "support"}`, "accept"},
		{"contact details in an operator's about", operator, `{"name": "ops", "about": "call 1234 5678"}`,
			"reject invalid: contact details aren't allowed [content.contact@about]"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			c := chainOf(t, new(inbox).open, rule(standard))
			in := test.by.Input(metadata(test.metadata), noon)
			if got := answer(decide(c, &policytest.Facts{}, seeded(t, in))); got != test.want {
				t.Errorf("got %q, want %q", got, test.want)
			}
		})
	}
}

// TestMetadataThatIsntOneWholeJSONObjectIsRefused: the rule reads a profile's metadata only when its content is one
// whole JSON object, with nothing before or after it but JSON's white space. Content it can't read so, it refuses in
// its own words, at the content, from any key: another reader may read it otherwise, as one skips a byte order mark
// and one reads characters between NULs as UTF-16, and find a name there the rule never saw.
func TestMetadataThatIsntOneWholeJSONObjectIsRefused(t *testing.T) {
	// utf16 is text as UTF-16 writes it, each character a NUL and its byte in an order: little-endian, the NUL after.
	utf16 := func(text string, littleEndian bool) string {
		var written []byte
		for _, b := range []byte(text) {
			if littleEndian {
				written = append(written, b, 0)
			} else {
				written = append(written, 0, b)
			}
		}
		return string(written)
	}
	tests := []struct {
		name     string
		by       policytest.Sender
		metadata string
		want     string
	}{
		{"one object, with white space around it", bob, " \t\r\n{\"name\": \"bob\"}\n ", "accept"},
		{"an empty object", bob, `{}`, "accept"},
		{"a byte order mark before the object", bob, "\ufeff" + `{"name": "Support"}`, "reject " + refusedMetadata},
		{"the object in UTF-16, little-endian", bob, utf16(`{"name": "Support"}`, true), "reject " + refusedMetadata},
		{"the object in UTF-16, big-endian", bob, utf16(`{"name": "Support"}`, false), "reject " + refusedMetadata},
		{"a second object after it", bob, `{"name": "bob"} {"name": "support"}`, "reject " + refusedMetadata},
		{"text after it", bob, `{"name": "bob"} support`, "reject " + refusedMetadata},
		{"metadata that stops being JSON after the name", bob, `{"name": "support", "about": `,
			"reject " + refusedMetadata},
		{"metadata cut after a value, its object never closed", bob, `{"name": "bob"`, "reject " + refusedMetadata},
		{"metadata that isn't an object", bob, `"support"`, "reject " + refusedMetadata},
		{"metadata that isn't JSON", bob, `name: support`, "reject " + refusedMetadata},
		{"no metadata at all", bob, ``, "reject " + refusedMetadata},
		{"metadata that isn't JSON, from an operator's key", operator, `name: ops`, "reject " + refusedMetadata},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			c := chainOf(t, new(inbox).open, rule(standard))
			in := test.by.Input(metadata(test.metadata), noon)
			if got := answer(decide(c, &policytest.Facts{}, seeded(t, in))); got != test.want {
				t.Errorf("got %q, want %q", got, test.want)
			}
		})
	}
}

// TestAReservedNameElsewhereIsntRefused: the reserved-name entry reads only a profile's names, so a listing or a note
// that uses one is accepted.
func TestAReservedNameElsewhereIsntRefused(t *testing.T) {
	for _, event := range []nostr.Event{
		listing("desk-1", "Support desk, oak", "a help desk for a small office"),
		note("support for every zorb"),
	} {
		c := chainOf(t, new(inbox).open, rule(standard))
		if got := answer(decide(c, &policytest.Facts{}, seeded(t, bob.Input(event, noon)))); got != "accept" {
			t.Errorf("kind %d: got %q, want it accepted", event.Kind, got)
		}
	}
}
