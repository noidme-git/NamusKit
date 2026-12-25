package gate_test

import (
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/gate"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// The keys the tests log in as and read for, as 64 lowercase hex digits: own is the connection's, other is a key
// that logged in to the relay on another connection, and tag is a group's tag, which has no private key and never
// logs in.
var (
	own   = strings.Repeat("a", 64)
	other = strings.Repeat("b", 64)
	tag   = strings.Repeat("c", 64)
	id    = strings.Repeat("d", 64)
)

// claims is a relay's record of the keys that logged in to it: each that has, and whether it proved itself with an
// attestation.
type claims map[string]bool

// Claimed reports whether key has logged in to the relay.
func (c claims) Claimed(key string) bool {
	_, found := c[key]
	return found
}

// Proven reports whether key has logged in to the relay with an attestation.
func (c claims) Proven(key string) bool {
	return c[key]
}

// relayClaims are the keys that logged in to the tests' relay, none with an attestation: own and other, never tag.
var relayClaims = claims{own: false, other: false}

// guest is a connection that hasn't logged in; loggedIn is one logged in as own.
var (
	guest    = gate.Session{Claims: relayClaims}
	loggedIn = gate.Session{Logins: []string{own}, Claims: relayClaims}
)

// kinds is the kinds given, as a rule lists them.
func kinds(given ...nostr.Kind) []nostr.Kind {
	return given
}

// mailboxReads is a mailbox relay's: gift wraps (1059) and signals wrapped the same way (21059) to their recipients,
// and everything else to logged-in connections.
var mailboxReads = gate.ReadPolicy{Rules: []gate.ReadRule{
	{Kinds: kinds(1059, 21059), Who: gate.Recipient},
	{Who: gate.AnyLogin},
}}

// listingsReads is a listings relay's: listings, profiles, labels and deletions to anyone, gift wraps to their
// recipients, and no other kind.
var listingsReads = gate.ReadPolicy{Rules: []gate.ReadRule{
	{Kinds: kinds(30402, 0, 1985, 5), Who: gate.Anyone},
	{Kinds: kinds(1059, 21059), Who: gate.Recipient},
}}

// wrapsFor is a filter for the gift wraps to the recipients given.
func wrapsFor(recipients ...string) string {
	return `{"kinds":[1059],"#p":["` + strings.Join(recipients, `","`) + `"]}`
}

// filters reads each of raw as a filter, as the gate reads a request's, failing the test on a refusal.
func filters(t *testing.T, raw ...string) []nostr.Filter {
	t.Helper()
	var read []nostr.Filter
	for _, text := range raw {
		filter, err := nostr.ParseFilter([]byte(text))
		if err != nil {
			t.Fatalf("ParseFilter(%s): %v", text, err)
		}
		read = append(read, filter)
	}
	return read
}

// wrapsAndLabels is a relay's that reads gift wraps to their recipients, and labels (1985) to who.
func wrapsAndLabels(who gate.Who) gate.ReadPolicy {
	return gate.ReadPolicy{Rules: []gate.ReadRule{
		{Kinds: kinds(1059), Who: gate.Recipient},
		{Kinds: kinds(1985), Who: who},
	}}
}

func TestReadPolicy(t *testing.T) {
	tests := []struct {
		name    string
		policy  gate.ReadPolicy
		session gate.Session
		filters []string
		want    gate.Refusal // "" for none
	}{
		// A listings relay, where guests read the public kinds.
		{"a guest reading listings", listingsReads, guest, []string{`{"kinds":[30402],"#g":["tdr1"]}`}, ""},
		{"a guest reading profiles", listingsReads, guest, []string{`{"kinds":[0],"authors":["` + own + `"]}`}, ""},
		{"a guest reading a kind no rule names", listingsReads, guest, []string{`{"kinds":[1]}`}, gate.ReadNotServed},
		{"a guest's filter with no kinds meets the recipient rule", mailboxReads, guest,
			[]string{`{"authors":["` + own + `"]}`}, gate.ReadNeedsLogin},
		{"a filter with no kinds matches every class", mailboxReads, loggedIn,
			[]string{`{"authors":["` + own + `"]}`}, gate.ReadNeedsRecipient},
		{"a filter with no kinds matches the kinds no rule names", listingsReads, loggedIn,
			[]string{`{"#p":["` + own + `"]}`}, gate.ReadNotServed},
		{"a guest's gift wraps on a listings relay", listingsReads, guest, []string{wrapsFor(tag)}, gate.ReadNeedsLogin},

		// A read no login can serve is refused as one, never with a call to log in.
		{"a guest's filter with no kinds, where the relay serves some kinds to no one", listingsReads, guest,
			[]string{`{"authors":["` + own + `"]}`}, gate.ReadNotServed},
		{"a guest's gift wraps beside a kind no rule names", listingsReads, guest,
			[]string{`{"kinds":[1059,1],"#p":["` + tag + `"]}`}, gate.ReadNotServed},
		{"a guest's gift wraps, and a kind no rule names in a second filter", listingsReads, guest,
			[]string{wrapsFor(tag), `{"kinds":[1]}`}, gate.ReadNotServed},
		{"a guest's gift wraps beside a kind its rule serves no one", wrapsAndLabels(gate.NoOne), guest,
			[]string{`{"kinds":[1059,1985],"#p":["` + tag + `"]}`}, gate.ReadNotServed},
		{"a guest's gift wraps beside a kind its rule names a who reads don't take", wrapsAndLabels(gate.Author), guest,
			[]string{`{"kinds":[1059,1985],"#p":["` + tag + `"]}`}, gate.ReadNotServed},

		// A mailbox relay, as today's gate reads with logins required: before a login, nothing.
		{"anonymous gift wraps", mailboxReads, guest, []string{wrapsFor(own)}, gate.ReadNeedsLogin},
		{"anonymous directory", mailboxReads, guest, []string{`{"kinds":[31500],"#d":["x"]}`}, gate.ReadNeedsLogin},
		{"anonymous, every gift wrap", mailboxReads, guest, []string{`{"kinds":[1059]}`}, gate.ReadNeedsLogin},

		// After a login as own.
		{"own gift wraps", mailboxReads, loggedIn, []string{wrapsFor(own)}, ""},
		{"own wrapped signals", mailboxReads, loggedIn, []string{`{"kinds":[21059],"#p":["` + own + `"]}`}, ""},
		{"a group's tag", mailboxReads, loggedIn, []string{wrapsFor(tag)}, ""},
		{"other kinds by tag", mailboxReads, loggedIn,
			[]string{`{"kinds":[1501],"#x":["aa"]}`, `{"kinds":[10050],"authors":["` + other + `"]}`}, ""},
		{"another key's", mailboxReads, loggedIn, []string{wrapsFor(other)}, gate.ReadNeedsRecipientLogin},
		{"own and another key's", mailboxReads, loggedIn, []string{wrapsFor(own, other)}, gate.ReadNeedsRecipientLogin},
		{"another key's in a second filter", mailboxReads, loggedIn,
			[]string{`{"kinds":[1],"limit":1}`, wrapsFor(other)}, gate.ReadNeedsRecipientLogin},
		{"another key's, no kinds", mailboxReads, loggedIn,
			[]string{`{"#p":["` + other + `"]}`}, gate.ReadNeedsRecipientLogin},
		{"another key's, empty kinds, read as every kind", mailboxReads, loggedIn,
			[]string{`{"kinds":[],"#p":["` + other + `"]}`}, gate.ReadNeedsRecipientLogin},
		{"every gift wrap", mailboxReads, loggedIn, []string{`{"kinds":[1059],"limit":500}`}, gate.ReadNeedsRecipient},
		{"by ID", mailboxReads, loggedIn, []string{`{"ids":["` + id + `"]}`}, gate.ReadNeedsRecipient},
		{"by one-time author", mailboxReads, loggedIn,
			[]string{`{"kinds":[1059],"authors":["` + other + `"]}`}, gate.ReadNeedsRecipient},
		{"an empty #p names no recipient", mailboxReads, loggedIn, []string{`{"kinds":[1059],"#p":[]}`},
			gate.ReadNeedsRecipient},
		{"with no record of claims, a group's tag counts as claimed", mailboxReads,
			gate.Session{Logins: []string{own}}, []string{wrapsFor(tag)}, gate.ReadNeedsRecipientLogin},

		// How rules decide.
		{"the first rule that names a kind wins",
			gate.ReadPolicy{Rules: []gate.ReadRule{{Kinds: kinds(1), Who: gate.Anyone}, {Kinds: kinds(1), Who: gate.NoOne}}},
			guest, []string{`{"kinds":[1]}`}, ""},
		{"a rule with no kinds decides the kinds before it doesn't",
			gate.ReadPolicy{Rules: []gate.ReadRule{{Kinds: kinds(1), Who: gate.NoOne}, {Who: gate.Anyone}}},
			guest, []string{`{"kinds":[1]}`}, gate.ReadNotServed},
		{"a rule that decides no kind isn't met by a filter with no kinds",
			gate.ReadPolicy{Rules: []gate.ReadRule{
				{Kinds: kinds(1), Who: gate.Anyone}, {Kinds: kinds(1), Who: gate.NoOne}, {Who: gate.Anyone}}},
			guest, []string{`{}`}, ""},
		{"a rule that decides one kind of several is met by a filter with no kinds",
			gate.ReadPolicy{Rules: []gate.ReadRule{
				{Kinds: kinds(1, 2), Who: gate.Anyone}, {Kinds: kinds(2, 3), Who: gate.NoOne}, {Who: gate.Anyone}}},
			guest, []string{`{}`}, gate.ReadNotServed},
		{"an empty list of a rule's kinds names none",
			gate.ReadPolicy{Rules: []gate.ReadRule{{Kinds: []nostr.Kind{}, Who: gate.Anyone}}},
			guest, []string{`{"kinds":[1]}`}, gate.ReadNotServed},
		{"no rules serve nothing", gate.ReadPolicy{}, loggedIn, []string{`{"kinds":[1]}`}, gate.ReadNotServed},
		{"a who no rule takes refuses",
			gate.ReadPolicy{Rules: []gate.ReadRule{{Who: "everyone"}}}, loggedIn, []string{`{"kinds":[1]}`},
			gate.ReadNotServed},
		{"a who left out refuses", gate.ReadPolicy{Rules: []gate.ReadRule{{}}}, loggedIn, []string{`{"kinds":[1]}`},
			gate.ReadNotServed},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, refused := test.policy.Check(test.session, filters(t, test.filters...)...)
			if got != test.want || refused != (test.want != "") {
				t.Errorf("Check = %q, %v; want %q", got, refused, test.want)
			}
		})
	}
}

func TestModeratorReads(t *testing.T) {
	moderator := strings.Repeat("e", 64)
	// reports is a listings relay's, with reports (kind 1984) served only to its moderators.
	reports := gate.ReadPolicy{
		Rules: []gate.ReadRule{
			{Kinds: kinds(1984), Who: gate.AnyModerator},
			{Kinds: kinds(30402, 0, 1985, 5), Who: gate.Anyone},
		},
		Moderators: []string{moderator},
	}
	tests := []struct {
		name    string
		policy  gate.ReadPolicy
		session gate.Session
		filter  string
		want    gate.Refusal
	}{
		{"a guest can't read reports", reports, guest, `{"kinds":[1984]}`, gate.ReadNeedsLogin},
		{"a login that isn't a moderator's can't", reports, loggedIn, `{"kinds":[1984]}`, gate.ReadNeedsModerator},
		{"a moderator can", reports, gate.Session{Logins: []string{own, moderator}}, `{"kinds":[1984]}`, ""},
		{"a guest's filter with no kinds meets the moderators' rule",
			gate.ReadPolicy{Rules: append(slices.Clone(reports.Rules), gate.ReadRule{Who: gate.Anyone})},
			guest, `{"ids":["` + id + `"]}`, gate.ReadNeedsLogin},
		{"a guest still reads listings", reports, guest, `{"kinds":[30402]}`, ""},
		{"with no moderators, no one can", gate.ReadPolicy{Rules: reports.Rules},
			gate.Session{Logins: []string{moderator}}, `{"kinds":[1984]}`, gate.ReadNeedsModerator},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, refused := test.policy.Check(test.session, filters(t, test.filter)...)
			if got != test.want || refused != (test.want != "") {
				t.Errorf("Check = %q, %v; want %q", got, refused, test.want)
			}
		})
	}
}

// A filter that reached the rule without package nostr's ParseFilter may give a recipient in another form. A relay
// that reads hex in any case would read it as the key it spells, so the rule takes it as a key it can't see.
func TestRecipientInAnotherForm(t *testing.T) {
	for _, recipient := range []string{strings.ToUpper(other), " " + other, other[:63]} {
		filter := nostr.Filter{Kinds: kinds(1059), Tags: map[string][]string{"p": {recipient}}}
		if got, refused := mailboxReads.Check(loggedIn, filter); !refused || got != gate.ReadNeedsRecipientLogin {
			t.Errorf("Check(#p %q) = %q, %v; want %q", recipient, got, refused, gate.ReadNeedsRecipientLogin)
		}
	}
}
