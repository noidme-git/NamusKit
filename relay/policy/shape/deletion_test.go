package shape_test

import (
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
)

// The keys of the two people the deletion tests name: alice sends every event (answer), and bob is someone else.
var (
	alice = nostrtest.NewSigner("alice").PublicKey()
	bob   = nostrtest.NewSigner("bob").PublicKey()
)

// deleting is a deletion (NIP-09, kind 5) with tags, which alice sends: a request to delete what they name.
func deleting(tags ...[]string) nostr.Event {
	return nostr.Event{CreatedAt: now.Unix(), Kind: 5, Tags: append([][]string{}, tags...), Content: "sold"}
}

func TestDeletionTakesOnlyOneThatNamesAnEvent(t *testing.T) {
	const deletion = `{"rule": "deletion"}`
	const worded = `{"rule": "deletion", "options": {"words": {"empty": "name what to delete"}}}`
	id := strings.Repeat("0f", 32)
	address := "30402:" + alice + ":bike"
	tests := []struct {
		name  string
		refs  bool
		rule  string
		event nostr.Event
		wants string
	}{
		{"an empty deletion", true, deletion, deleting(),
			"invalid: a deletion needs an e or a tag [deletion.empty]"},
		{"one that names only kinds", true, deletion, deleting([]string{"k", "30402"}),
			"invalid: a deletion needs an e or a tag [deletion.empty]"},
		{"an e and an a with no value, which name nothing", true, deletion, deleting([]string{"e"}, []string{"a"}),
			"invalid: a deletion needs an e or a tag [deletion.empty]"},
		{"an empty deletion, without rule references", false, deletion, deleting(),
			"invalid: a deletion needs an e or a tag"},
		{"an empty deletion, in the options' words", true, worded, deleting(),
			"invalid: name what to delete [deletion.empty]"},
		{"an event by its ID", true, deletion, deleting([]string{"e", id}), ""},
		{"an address", true, deletion, deleting([]string{"a", address}), ""},
		{"both, with a relay's hint", true, deletion,
			deleting([]string{"e", id, "wss://relay.example.org"}, []string{"a", address}), ""},
		{"an event of another kind, with no tags", true, deletion,
			nostr.Event{CreatedAt: now.Unix(), Kind: 1, Tags: [][]string{}, Content: "hello"}, ""},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			c := built(t, test.refs, test.rule)
			if got := answer(c, test.event, now); got != test.wants {
				t.Errorf("answered %q, want %q", got, test.wants)
			}
		})
	}
}

func TestDeletionTakesOnlyTheKindsItMayDelete(t *testing.T) {
	const listings = `{"rule": "deletion", "options": {"targets": [30402, 1], "requireK": true}}`
	const anyKind = `{"rule": "deletion", "options": {"requireK": true,
		"words": {"kind": "that kind can't be deleted here", "missing": "name the kinds to delete"}}}`
	const optional = `{"rule": "deletion", "options": {"targets": [30402]}}`
	const unread = `{"rule": "deletion"}`
	const refused = "invalid: a deletion names a kind this relay doesn't delete [deletion.kind@k]"
	const missing = "invalid: a deletion needs a k tag [deletion.missing@k]"
	e := []string{"e", strings.Repeat("0f", 32)}
	k := func(kind string) []string { return []string{"k", kind} }
	tests := []struct {
		name  string
		rule  string
		event nostr.Event
		wants string
	}{
		{"a kind it may delete", listings, deleting(e, k("30402")), ""},
		{"two kinds it may delete", listings, deleting(e, k("30402"), k("1")), ""},
		{"k equal to 5, which would delete a deletion", listings, deleting(e, k("5")), refused},
		{"a kind it may delete, then 5", listings, deleting(e, k("30402"), k("5")), refused},
		{"a kind its targets don't list", listings, deleting(e, k("7")), refused},
		{"a k that isn't a kind", listings, deleting(e, k("listing")), refused},
		{"a kind with a leading zero", listings, deleting(e, k("01")), refused},
		{"a kind past 65,535", listings, deleting(e, k("65536")), refused},
		{"a kind that reads as 1, a target, when cut to 32 bits", listings, deleting(e, k("4294967297")), refused},
		{"no k, where one is required", listings, deleting(e), missing},
		{"a k with no value, where one is required", listings, deleting(e, []string{"k"}), missing},
		{"an empty deletion, before its kinds", listings, deleting(k("5")),
			"invalid: a deletion needs an e or a tag [deletion.empty]"},
		{"any kind but 5, where its options list none", anyKind, deleting(e, k("7")), ""},
		{"k equal to 5, in the options' words", anyKind, deleting(e, k("5")),
			"invalid: that kind can't be deleted here [deletion.kind@k]"},
		{"no k, in the options' words", anyKind, deleting(e), "invalid: name the kinds to delete [deletion.missing@k]"},
		{"no k, where none is required", optional, deleting(e), ""},
		{"a kind its targets don't list, where none is required", optional, deleting(e, k("1")), refused},
		{"k equal to 5, where its options ask nothing of kinds", unread, deleting(e, k("5")), ""},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			c := built(t, true, test.rule)
			if got := answer(c, test.event, now); got != test.wants {
				t.Errorf("answered %q, want %q", got, test.wants)
			}
		})
	}
}

func TestDeletionTakesOnlyItsAuthorsAddresses(t *testing.T) {
	const own = `{"rule": "deletion", "options": {"ownOnly": true}}`
	const worded = `{"rule": "deletion", "options": {"ownOnly": true, "words": {"foreign": "delete only your own"}}}`
	const anyone = `{"rule": "deletion"}`
	const foreign = "invalid: a deletion names an address that isn't its author's [deletion.foreign@a]"
	e := []string{"e", strings.Repeat("0f", 32)}
	a := func(address string) []string { return []string{"a", address} }
	tests := []struct {
		name  string
		rule  string
		event nostr.Event
		wants string
	}{
		{"its author's address", own, deleting(a("30402:" + alice + ":bike")), ""},
		{"its author's replaceable event", own, deleting(a("10003:" + alice + ":")), ""},
		{"a foreign a: another's address", own, deleting(a("30402:" + bob + ":bike")), foreign},
		{"its author's address, then another's", own,
			deleting(a("30402:"+alice+":bike"), a("30402:"+bob+":bike")), foreign},
		{"an a that isn't an address", own, deleting(e, a("bike")), foreign},
		{"an a of a kind no address has", own, deleting(a("1:" + alice + ":bike")), foreign},
		{"its author's key in capitals", own, deleting(a("30402:" + strings.ToUpper(alice) + ":bike")), foreign},
		{"an a with no value, which names nothing", own, deleting(e, []string{"a"}), ""},
		{"an event by its ID, whose author a deletion doesn't say", own, deleting(e), ""},
		{"a foreign a, in the options' words", worded, deleting(a("30402:" + bob + ":bike")),
			"invalid: delete only your own [deletion.foreign@a]"},
		{"a foreign a, where its options don't ask", anyone, deleting(a("30402:" + bob + ":bike")), ""},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			c := built(t, true, test.rule)
			if got := answer(c, test.event, now); got != test.wants {
				t.Errorf("answered %q, want %q", got, test.wants)
			}
		})
	}
}

func TestDeletionRefusesOptions(t *testing.T) {
	tests := []struct {
		name  string
		rule  string
		wants []string
	}{
		{"5 among its targets", `{"rule": "deletion", "options": {"targets": [30402, 5]}}`,
			[]string{"$.rules[0].options.targets[1]: kind 5: a deletion never deletes a deletion"}},
		{"5 twice", `{"rule": "deletion", "options": {"targets": [5, 5]}}`, []string{
			"$.rules[0].options.targets[0]: kind 5: a deletion never deletes a deletion",
			"$.rules[0].options.targets[1]: a kind the rule lists twice",
		}},
		{"no targets", `{"rule": "deletion", "options": {"targets": []}}`,
			[]string{"$.rules[0].options.targets: no kinds"}},
		{"targets outside 0 to 65,535, and one given twice",
			`{"rule": "deletion", "options": {"targets": [1, -1, 65536, 1]}}`, []string{
				"$.rules[0].options.targets[1]: a kind outside 0 to 65,535",
				"$.rules[0].options.targets[2]: a kind outside 0 to 65,535",
				"$.rules[0].options.targets[3]: a kind the rule lists twice",
			}},
		{"words a client can't read", `{"rule": "deletion", "options": {"words": {
			"empty": "name one [deletion.empty]", "foreign": "not\nyours", "kind": "", "missing": "say the kinds"}}}`,
			[]string{
				"$.rules[0].options.words.empty: words that aren't one line a client reads as a reason's",
				"$.rules[0].options.words.foreign: words that aren't one line a client reads as a reason's",
			}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			checkRefusals(t, nil, test.wants, test.rule)
		})
	}
}

func TestDeletionLeavesTheLengthOfItsReasonToSize(t *testing.T) {
	// A deletion's content, the reason it gives, is limited as any kind's content is, by the size rule, so a relay
	// publishes that limit with its others. A profile lists kind 5 there: here at 1 KiB, after the deletion rule.
	c := built(t, true, `{"rule": "deletion"}`, `{"rule": "size", "options": {"limits": [
		{"kinds": [5], "maxContent": {"bytes": 1024}, "words": {"content": "a deletion's reason is too long"}}]}}`)
	because := func(event nostr.Event, length int) nostr.Event {
		event.Content = strings.Repeat("x", length)
		return event
	}
	e := []string{"e", strings.Repeat("0f", 32)}
	tests := []struct {
		name  string
		event nostr.Event
		wants string
	}{
		{"a reason of 1 KiB", because(deleting(e), 1024), ""},
		{"a reason a byte longer", because(deleting(e), 1025),
			"invalid: a deletion's reason is too long [size.content@content]"},
		{"an empty deletion with a long reason, which the deletion rule refuses first", because(deleting(), 1025),
			"invalid: a deletion needs an e or a tag [deletion.empty]"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := answer(c, test.event, now); got != test.wants {
				t.Errorf("answered %q, want %q", got, test.wants)
			}
		})
	}
}
