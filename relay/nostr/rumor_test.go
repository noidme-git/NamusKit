package nostr_test

import (
	"errors"
	"reflect"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// sampleRumor is the sample note unsigned, as a rumor: the sample's fields and its ID, which BIP-340's reference
// implementation made outside this module, with no sig, in NIP-01's order.
const sampleRumor = `{"id":"` + sampleID + `","pubkey":"` + samplePubKey + `","created_at":1700000000,"kind":1,` +
	`"tags":[],"content":"hello"}`

// rumorEdited is sampleRumor with its first old replaced by replacement.
func rumorEdited(old, replacement string) string {
	return strings.Replace(sampleRumor, old, replacement, 1)
}

// unsignedSample is the sample note as ParseRumor gives it: its ID, and no sig.
func unsignedSample() nostr.Event {
	return nostr.Event{ID: sampleID, PubKey: samplePubKey, CreatedAt: 1700000000, Kind: 1, Tags: [][]string{},
		Content: "hello"}
}

func TestParseRumorReadsARumor(t *testing.T) {
	tests := []struct {
		name string
		raw  string
	}{
		{"in NIP-01's order", sampleRumor},
		{"with its keys sorted, as the Swift kits write it", `{"content":"hello","created_at":1700000000,"id":"` +
			sampleID + `","kind":1,"pubkey":"` + samplePubKey + `","tags":[]}`},
		{"without its id", rumorEdited(`"id":"`+sampleID+`",`, ``)},
		{"with an empty sig, which some clients write", rumorEdited(`"content":"hello"`, `"content":"hello","sig":""`)},
		{"with a signature, which isn't kept", rumorEdited(`"content":"hello"`,
			`"content":"hello","sig":"`+sampleSig+`"`)},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParseRumor", []byte(test.raw))
			got, err := nostr.ParseRumor([]byte(test.raw))
			if err != nil {
				t.Fatalf("ParseRumor: %v", err)
			}
			if want := unsignedSample(); !reflect.DeepEqual(got, want) {
				t.Errorf("ParseRumor:\n got %#v\nwant %#v", got, want)
			}
		})
	}
}

func TestParseRumorIsStrict(t *testing.T) {
	tests := []struct {
		name string
		raw  string
		want error
	}{
		{"an id that isn't its hash", rumorEdited(sampleID, strings.Repeat("0", 64)), nostr.WrongID},
		{"an id that isn't hex", rumorEdited(sampleID, strings.ToUpper(sampleID)),
			strict.Errors{{Path: "$.id", Problem: nostr.NotLowercaseHex}}},
		{"no pubkey", rumorEdited(`"pubkey":"`+samplePubKey+`",`, ``),
			strict.Errors{{Path: "$.pubkey", Problem: nostr.NoValue}}},
		{"a pubkey that isn't hex", rumorEdited(samplePubKey, "npub"),
			strict.Errors{{Path: "$.pubkey", Problem: nostr.NotLowercaseHex}}},
		{"a date before 1970", rumorEdited(`1700000000`, `-1`),
			strict.Errors{{Path: "$.created_at", Problem: nostr.OutOfRange}}},
		{"a kind past 65,535", rumorEdited(`"kind":1`, `"kind":65536`),
			strict.Errors{{Path: "$.kind", Problem: nostr.OutOfRange}}},
		{"a tag with no name", rumorEdited(`"tags":[]`, `"tags":[["t","go"],[]]`),
			strict.Errors{{Path: "$.tags[1]", Problem: nostr.UnnamedTag}}},
		{"no content", rumorEdited(`,"content":"hello"`, ``),
			strict.Errors{{Path: "$.content", Problem: nostr.NoValue}}},
		{"a key no event has", rumorEdited(`"content"`, `"extra":true,"content"`),
			strict.Errors{{Path: "$.extra", Problem: strict.UnknownKey}}},
		{"a key given twice", rumorEdited(`"content":"hello"`, `"content":"hello","content":"bye"`),
			strict.Errors{{Path: "$.content", Problem: strict.DuplicateKey}}},
		{"a sig that isn't text", rumorEdited(`"content":"hello"`, `"content":"hello","sig":0`),
			strict.Errors{{Path: "$.sig", Problem: strict.WrongType}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParseRumor", []byte(test.raw))
			_, err := nostr.ParseRumor([]byte(test.raw))
			var refusals strict.Errors
			switch {
			case errors.As(test.want, &refusals):
				if !reflect.DeepEqual(err, test.want) {
					t.Errorf("got %v, want %v", err, test.want)
				}
			case !errors.Is(err, test.want):
				t.Errorf("got %v, want %v", err, test.want)
			}
		})
	}
}

func TestMarshalRumorWritesSixKeys(t *testing.T) {
	rumor := unsignedSample()
	rumor.Tags = nil
	rumor.Sig = sampleSig
	if got := string(rumor.MarshalRumor()); got != sampleRumor {
		t.Errorf("MarshalRumor:\n got %s\nwant %s", got, sampleRumor)
	}

	escaped := nostr.Event{PubKey: samplePubKey, CreatedAt: 1, Kind: 14, Tags: [][]string{{"p", samplePubKey, "<&>"}},
		Content: "line\nquote \" tab \t nul \x00   \U0001F984"}
	escaped.ID = escaped.ComputeID()
	read, err := nostr.ParseRumor(escaped.MarshalRumor())
	if err != nil {
		t.Fatalf("ParseRumor of MarshalRumor: %v", err)
	}
	if !reflect.DeepEqual(read, escaped) {
		t.Errorf("read back:\n got %#v\nwant %#v", read, escaped)
	}
}
