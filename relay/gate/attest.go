package gate

import "slices"

// AttestMode is how a write rule asks for an attestation: proof from an attestation provider, such as App Attest,
// that the app the policy names, on a real device, made the connection's login.
type AttestMode string

// The modes a write rule asks for an attestation in.
const (
	// AttestOff asks for none; it's the zero value's.
	AttestOff AttestMode = "off"
	// AttestLog asks for one and refuses nothing: a write without it goes on, and its decision says so, for the
	// relay's counts.
	AttestLog AttestMode = "log"
	// AttestRequire refuses a write without one. Any value but those above asks as AttestRequire does.
	AttestRequire AttestMode = "require"
)

// AttestScope is which writes an attestation is asked of.
type AttestScope string

// The scopes of the writes an attestation is asked of.
const (
	// NewKeys asks it of a key that has never proven itself on the relay: once a key has logged in with one, its
	// writes need none, on any connection.
	NewKeys AttestScope = "new"
	// EveryConnection asks it of every connection that writes. Any value but NewKeys asks as EveryConnection does.
	EveryConnection AttestScope = "all"
)

// AttestPolicy is how a relay takes attestations: of which apps, and of which writes.
type AttestPolicy struct {
	// Scope is which writes the rules' modes ask an attestation of.
	Scope AttestScope
	// Apps are the apps whose attestations the relay takes, as their provider names them: App Attest's App ID, a
	// team's ID and the app's bundle ID. With none, it takes no attestation.
	Apps []string
}

// Attestation is what an attestation provider verified of the proof a login carried, once it checked its signatures
// and certificates: the app and device that made it, the challenge it was made over, and what tells it from every
// other the provider made. The policy checks the rest (Check).
type Attestation struct {
	// App is the app that made it, as the provider names it.
	App string
	// Device is the device's ID, as the provider gives it (App Attest's key ID). A ban names a device by the keyed
	// hash package bans' DeviceValue gives, never by this; never log it.
	Device string
	// Challenge is the connection's challenge (NIP-42) the proof was made over.
	Challenge string
	// ID tells this attestation from every other the provider made: App Attest's key ID and counter, say.
	ID string
}

// Seen holds the IDs of the attestations a relay has taken, for as long as one could be sent again.
type Seen interface {
	// Has reports whether the relay took an attestation with id.
	Has(id string) bool
}

// AttestError is an attestation the policy doesn't take.
type AttestError string

// Error renders the refusal.
func (e AttestError) Error() string {
	return string(e)
}

// The attestations a policy doesn't take.
const (
	// ErrAttestApp is an attestation of an app the policy doesn't name.
	ErrAttestApp AttestError = "gate: an attestation of an app the policy doesn't name"
	// ErrAttestChallenge is an attestation made over a challenge other than the connection's.
	ErrAttestChallenge AttestError = "gate: an attestation made over another challenge"
	// ErrAttestReplayed is an attestation the relay took before, or one with no ID to tell.
	ErrAttestReplayed AttestError = "gate: an attestation taken before"
)

// Check returns nil when the policy takes a, made for a connection whose challenge is challenge: an attestation of an
// app it names (ErrAttestApp), made over that challenge (ErrAttestChallenge), and with an ID seen doesn't have
// (ErrAttestReplayed). With no seen, it can't tell a replay, so it takes none. The connection then holds an
// attestation (Session.Attested), and the relay adds a's ID to seen.
func (p AttestPolicy) Check(a Attestation, challenge string, seen Seen) error {
	switch {
	case a.App == "" || !slices.Contains(p.Apps, a.App):
		return ErrAttestApp
	case a.Challenge == "" || a.Challenge != challenge:
		return ErrAttestChallenge
	case a.ID == "" || seen == nil || seen.Has(a.ID):
		return ErrAttestReplayed
	}
	return nil
}

// decide is what mode decides of a write by s whose keys are keys: those whose standing counts under NewKeys.
func (p AttestPolicy) decide(mode AttestMode, s Session, keys []string) WriteDecision {
	if mode == "" || mode == AttestOff || p.isMet(s, keys) {
		return WriteDecision{}
	}
	if mode == AttestLog {
		return WriteDecision{Unattested: true}
	}
	return WriteDecision{Refusal: WriteNeedsAttestation, Unattested: true}
}

// isMet reports whether a write by s whose keys are keys has the attestation the policy's scope asks for: the
// connection holds one, or, under NewKeys, one of keys proved itself before.
func (p AttestPolicy) isMet(s Session, keys []string) bool {
	return s.Attested || p.Scope == NewKeys && slices.ContainsFunc(keys, s.proven)
}
