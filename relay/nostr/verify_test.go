package nostr_test

import (
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

// sampleEvent is the signed sample note, with no tags.
func sampleEvent() nostr.Event {
	return nostr.Event{
		ID: sampleID, PubKey: samplePubKey, CreatedAt: 1700000000, Kind: 1, Tags: [][]string{}, Content: "hello",
		Sig: sampleSig,
	}
}

// rehashed is event with its ID made again from its fields, so only its signature can be wrong.
func rehashed(event nostr.Event) nostr.Event {
	event.ID = event.ComputeID()
	return event
}

func TestVerify(t *testing.T) {
	// BIP-340's vector 1's public key, which didn't sign the sample; and vector 5's, which isn't on the curve.
	const otherKey = "dff1d77f2a671c5f36183726db2341be58feae1da2deced843240f7b502ba659"
	const offCurveKey = "eefdea4cdb677750a420fee807eacf21eb9898ae79b9768766e4faa04a2d4a34"
	flipped := sampleSig[:127] + "1"
	if sampleSig[127] == '1' {
		flipped = sampleSig[:127] + "2"
	}
	tests := []struct {
		name  string
		event nostr.Event
		want  error
	}{
		{"the signed sample", sampleEvent(), nil},
		{"its content changed after signing", func() nostr.Event { e := sampleEvent(); e.Content = "hellO"; return e }(),
			nostr.WrongID},
		{"its date changed after signing", func() nostr.Event { e := sampleEvent(); e.CreatedAt++; return e }(),
			nostr.WrongID},
		{"its ID in uppercase", func() nostr.Event { e := sampleEvent(); e.ID = strings.ToUpper(e.ID); return e }(),
			nostr.WrongID},
		{"a signature changed in its last digit",
			func() nostr.Event { e := sampleEvent(); e.Sig = flipped; return e }(), nostr.BadSignature},
		{"another key, which didn't sign it",
			rehashed(func() nostr.Event { e := sampleEvent(); e.PubKey = otherKey; return e }()), nostr.BadSignature},
		{"a key off the curve",
			rehashed(func() nostr.Event { e := sampleEvent(); e.PubKey = offCurveKey; return e }()), nostr.BadSignature},
		{"a signature in uppercase",
			func() nostr.Event { e := sampleEvent(); e.Sig = strings.ToUpper(e.Sig); return e }(), nostr.BadSignature},
		{"no signature", func() nostr.Event { e := sampleEvent(); e.Sig = ""; return e }(), nostr.BadSignature},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := test.event.Verify(); got != test.want {
				t.Errorf("Verify: got %v, want %v", got, test.want)
			}
		})
	}
}
