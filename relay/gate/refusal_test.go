package gate_test

import (
	"testing"

	"github.com/noidme-git/NamusKit/relay/gate"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

func TestWordsReason(t *testing.T) {
	tests := []struct {
		refusal gate.Refusal
		want    string // as a relay sends it
	}{
		{gate.ReadNeedsLogin, "auth-required: log in to read from this relay [read.login]"},
		{gate.ReadNeedsRecipient, "restricted: these events are read by their recipient (#p) [read.recipient]"},
		{gate.ReadNeedsRecipientLogin, "auth-required: log in as the key these events are for [read.recipient-key]"},
		{gate.ReadNeedsModerator, "restricted: only moderators read these events [read.moderators]"},
		{gate.ReadNotServed, "restricted: this relay doesn't serve these events [read.none]"},
		{gate.WriteNeedsLogin, "auth-required: log in to publish [write.login]"},
		{gate.WriteNeedsAuthor, "auth-required: log in as the author to publish [write.author]"},
		{gate.WriteNotTaken, "restricted: this relay doesn't take these events [write.none]"},
		{gate.WriteNeedsAttestation, "auth-required: log in with an attestation to publish [write.attest]"},
		{gate.LoginBanned, "restricted: this login is refused [ban.login]"},
	}
	for _, test := range tests {
		t.Run(string(test.refusal), func(t *testing.T) {
			reason := gate.Words(nil).Reason(test.refusal)
			if got := reason.String(); got != test.want {
				t.Errorf("Reason = %q; want %q", got, test.want)
			}
			if err := reason.Validate(); err != nil {
				t.Errorf("Validate: %v", err)
			}
		})
	}
}

func TestWordsFromAProfile(t *testing.T) {
	words := gate.Words{gate.ReadNeedsRecipient: "gift wraps are read by their recipient (#p)"}
	reason := words.Reason(gate.ReadNeedsRecipient)
	want := nostr.Reason{Code: nostr.CodeRestricted, Words: "gift wraps are read by their recipient (#p)",
		Rule: "read.recipient"}
	if reason != want {
		t.Fatalf("Reason = %+v; want %+v", reason, want)
	}
	if got := words.Reason(gate.ReadNeedsLogin).Words; got != "log in to read from this relay" {
		t.Errorf("a refusal the profile doesn't word = %q; want the package's own", got)
	}
}
