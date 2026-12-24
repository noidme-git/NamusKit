package gate_test

import (
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/gate"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// operator is the key of the operator of the tests' relay.
var operator = strings.Repeat("f", 64)

// eventOf is an event of kind by author, as the gate reads an EVENT's: the rules read its kind and pubkey alone.
func eventOf(kind nostr.Kind, author string) nostr.Event {
	return nostr.Event{ID: id, PubKey: author, Kind: kind, Tags: [][]string{}}
}

// mailboxWrites is a mailbox relay's: gift wraps (1059) and signals wrapped the same way (21059) from any login,
// since a wrap's author is a one-time key, and everything else from its author.
var mailboxWrites = gate.WritePolicy{Rules: []gate.WriteRule{
	{Kinds: kinds(1059, 21059), Who: gate.AnyLogin},
	{Who: gate.Author},
}}

// listingsWrites is a listings relay's: listings, profiles, deletions and reports from their authors, gift wraps from
// any login, and no other kind but from its operator.
var listingsWrites = gate.WritePolicy{
	Rules: []gate.WriteRule{
		{Kinds: kinds(30402, 0, 5, 1984), Who: gate.Author},
		{Kinds: kinds(1059, 21059), Who: gate.AnyLogin},
	},
	Operators: []string{operator},
}

func TestWritePolicy(t *testing.T) {
	asOther := gate.Session{Logins: []string{other}, Claims: relayClaims}
	asOperator := gate.Session{Logins: []string{operator}, Claims: relayClaims}
	tests := []struct {
		name    string
		policy  gate.WritePolicy
		session gate.Session
		event   nostr.Event
		want    gate.Refusal // "" for none
	}{
		{"an EVENT from a connection not logged in", listingsWrites, guest, eventOf(30402, own), gate.WriteNeedsAuthor},
		{"an EVENT from one logged in as another key", listingsWrites, asOther, eventOf(30402, own),
			gate.WriteNeedsAuthor},
		{"an EVENT from its author", listingsWrites, loggedIn, eventOf(30402, own), ""},
		{"an EVENT from its author, among other keys", listingsWrites,
			gate.Session{Logins: []string{other, own}}, eventOf(30402, own), ""},
		{"a wrap from a logged-in connection", listingsWrites, asOther, eventOf(1059, tag), ""},
		{"a wrap from a connection not logged in", listingsWrites, guest, eventOf(1059, tag), gate.WriteNeedsLogin},
		{"a kind no rule names", listingsWrites, loggedIn, eventOf(1, own), gate.WriteNotTaken},
		{"an operator writes a kind no rule names", listingsWrites, asOperator, eventOf(30078, operator), ""},
		{"an operator writes another key's event", listingsWrites, asOperator, eventOf(30402, own), ""},
		{"an operator logged in beside another key", listingsWrites,
			gate.Session{Logins: []string{own, operator}}, eventOf(1, own), ""},
		{"with no operators, no one is exempt", mailboxWrites, asOperator, eventOf(1, own), gate.WriteNeedsAuthor},
		{"a mailbox wrap from a login", mailboxWrites, loggedIn, eventOf(21059, tag), ""},
		{"a mailbox note from its author", mailboxWrites, loggedIn, eventOf(1, own), ""},
		{"anyone writes", gate.WritePolicy{Rules: []gate.WriteRule{{Who: gate.Anyone}}}, guest, eventOf(1, own), ""},
		{"no one writes", gate.WritePolicy{Rules: []gate.WriteRule{{Who: gate.NoOne}}}, loggedIn, eventOf(1, own),
			gate.WriteNotTaken},
		{"no rules take nothing", gate.WritePolicy{}, loggedIn, eventOf(1, own), gate.WriteNotTaken},
		{"the first rule that names a kind wins",
			gate.WritePolicy{Rules: []gate.WriteRule{{Kinds: kinds(1), Who: gate.NoOne}, {Who: gate.Anyone}}},
			loggedIn, eventOf(1, own), gate.WriteNotTaken},
		{"a who writes don't take refuses",
			gate.WritePolicy{Rules: []gate.WriteRule{{Who: gate.Recipient}}}, loggedIn, eventOf(1, own),
			gate.WriteNotTaken},
		{"a who left out refuses", gate.WritePolicy{Rules: []gate.WriteRule{{}}}, loggedIn, eventOf(1, own),
			gate.WriteNotTaken},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := test.policy.Check(test.session, test.event); got != (gate.WriteDecision{Refusal: test.want}) {
				t.Errorf("Check = %+v; want refusal %q", got, test.want)
			}
		})
	}
}
