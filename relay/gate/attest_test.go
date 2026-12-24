package gate_test

import (
	"errors"
	"testing"

	"github.com/noidme-git/NamusKit/relay/gate"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// The app the tests' relay takes attestations of, as App Attest names one: a team's ID and a bundle ID.
const app = "TEAM000001.org.example.listings"

// seen is a relay's record of the attestations it took: true for each ID it has.
type seen map[string]bool

// Has reports whether the relay took an attestation with id.
func (s seen) Has(id string) bool {
	return s[id]
}

func TestAttestModes(t *testing.T) {
	// policy is a listings relay's, whose listings come from their authors and wraps from any login, each asking
	// for an attestation in mode, of the writes scope names.
	policy := func(mode gate.AttestMode, scope gate.AttestScope) gate.WritePolicy {
		return gate.WritePolicy{
			Rules: []gate.WriteRule{
				{Kinds: kinds(30402), Who: gate.Author, Attest: mode},
				{Kinds: kinds(1059), Who: gate.AnyLogin, Attest: mode},
			},
			Operators: []string{operator},
			Attest:    gate.AttestPolicy{Scope: scope, Apps: []string{app}},
		}
	}
	// The connections: one logged in as own, which holds an attestation; one logged in as own, which has proven
	// itself on another connection; one logged in as own and other, of which other has; and one neither.
	attested := gate.Session{Logins: []string{own}, Attested: true, Claims: relayClaims}
	provenOwn := gate.Session{Logins: []string{own}, Claims: claims{own: true}}
	provenOther := gate.Session{Logins: []string{own, other}, Claims: claims{own: false, other: true}}
	neither := loggedIn
	refused := gate.WriteDecision{Refusal: gate.WriteNeedsAttestation, Unattested: true}
	noted := gate.WriteDecision{Unattested: true}
	passed := gate.WriteDecision{}
	tests := []struct {
		name    string
		policy  gate.WritePolicy
		session gate.Session
		event   nostr.Event
		want    gate.WriteDecision
	}{
		{"off asks for none", policy(gate.AttestOff, gate.EveryConnection), neither, eventOf(30402, own), passed},
		{"a mode left out asks for none", policy("", gate.EveryConnection), neither, eventOf(30402, own), passed},
		{"log notes a write without one", policy(gate.AttestLog, gate.EveryConnection), neither, eventOf(30402, own),
			noted},
		{"log passes one with it", policy(gate.AttestLog, gate.EveryConnection), attested, eventOf(30402, own), passed},
		{"require refuses a write without one", policy(gate.AttestRequire, gate.EveryConnection), neither,
			eventOf(30402, own), refused},
		{"require passes one with it", policy(gate.AttestRequire, gate.EveryConnection), attested,
			eventOf(30402, own), passed},
		{"every connection asks it of a key that proved itself before",
			policy(gate.AttestRequire, gate.EveryConnection), provenOwn, eventOf(30402, own), refused},
		{"a scope left out asks as every connection does", policy(gate.AttestRequire, ""), provenOwn,
			eventOf(30402, own), refused},
		{"new keys pass a key that proved itself before", policy(gate.AttestRequire, gate.NewKeys), provenOwn,
			eventOf(30402, own), passed},
		{"new keys refuse a key that never did", policy(gate.AttestRequire, gate.NewKeys), neither,
			eventOf(30402, own), refused},
		{"new keys pass a connection that holds one", policy(gate.AttestRequire, gate.NewKeys), attested,
			eventOf(30402, own), passed},
		{"new keys note under log", policy(gate.AttestLog, gate.NewKeys), neither, eventOf(30402, own), noted},
		{"new keys ask it of the author, not of another key on the connection",
			policy(gate.AttestRequire, gate.NewKeys), provenOther, eventOf(30402, own), refused},
		{"new keys pass a wrap from a connection with a proven key", policy(gate.AttestRequire, gate.NewKeys),
			provenOther, eventOf(1059, tag), passed},
		{"with no record of claims, no key has proven itself", policy(gate.AttestRequire, gate.NewKeys),
			gate.Session{Logins: []string{own}}, eventOf(30402, own), refused},
		{"a mode it doesn't name asks as require does", policy("sometimes", gate.EveryConnection), neither,
			eventOf(30402, own), refused},
		{"an operator needs none", policy(gate.AttestRequire, gate.EveryConnection),
			gate.Session{Logins: []string{operator}}, eventOf(30402, operator), passed},
		{"the rule's who decides first", policy(gate.AttestRequire, gate.EveryConnection), guest,
			eventOf(30402, own), gate.WriteDecision{Refusal: gate.WriteNeedsAuthor}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := test.policy.Check(test.session, test.event); got != test.want {
				t.Errorf("Check = %+v; want %+v", got, test.want)
			}
		})
	}
}

func TestAttestPolicyCheck(t *testing.T) {
	const challenge = "0123456789abcdef0123456789abcdef"
	policy := gate.AttestPolicy{Scope: gate.NewKeys, Apps: []string{app}}
	valid := gate.Attestation{App: app, Device: "device-1", Challenge: challenge, ID: "device-1:7"}
	with := func(change func(*gate.Attestation)) gate.Attestation {
		a := valid
		change(&a)
		return a
	}
	tests := []struct {
		name   string
		policy gate.AttestPolicy
		a      gate.Attestation
		seen   gate.Seen
		want   error
	}{
		{"one it takes", policy, valid, seen{"device-1:6": true}, nil},
		{"another app's", policy, with(func(a *gate.Attestation) { a.App = "TEAM000001.org.example.other" }),
			seen{}, gate.ErrAttestApp},
		{"with no apps, none", gate.AttestPolicy{}, valid, seen{}, gate.ErrAttestApp},
		{"one that names no app, though the policy lists an empty name", gate.AttestPolicy{Apps: []string{""}},
			with(func(a *gate.Attestation) { a.App = "" }), seen{}, gate.ErrAttestApp},
		{"over another connection's challenge", policy,
			with(func(a *gate.Attestation) { a.Challenge = "fedcba9876543210fedcba9876543210" }), seen{},
			gate.ErrAttestChallenge},
		{"over no challenge", policy, with(func(a *gate.Attestation) { a.Challenge = "" }), seen{},
			gate.ErrAttestChallenge},
		{"a replayed one", policy, valid, seen{"device-1:7": true}, gate.ErrAttestReplayed},
		{"one with no ID", policy, with(func(a *gate.Attestation) { a.ID = "" }), seen{}, gate.ErrAttestReplayed},
		{"with no record of what was seen, none", policy, valid, nil, gate.ErrAttestReplayed},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if err := test.policy.Check(test.a, challenge, test.seen); !errors.Is(err, test.want) {
				t.Errorf("Check = %v; want %v", err, test.want)
			}
		})
	}
	t.Run("over no challenge, for a connection with none", func(t *testing.T) {
		if err := policy.Check(with(func(a *gate.Attestation) { a.Challenge = "" }), "", seen{}); !errors.Is(err,
			gate.ErrAttestChallenge) {
			t.Errorf("Check = %v; want %v", err, gate.ErrAttestChallenge)
		}
	})
}
