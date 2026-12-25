package seal_test

import (
	"bytes"
	"context"
	"encoding/hex"
	"errors"
	"io"
	"reflect"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/seal"
	"github.com/noidme-git/NamusKit/relay/seal/sealtest"
)

// zeros reads as an endless run of zero bytes: BIP-340's auxiliary randomness all zero, as nostrtest signs.
type zeros struct{}

func (zeros) Read(data []byte) (int, error) {
	clear(data)
	return len(data), nil
}

// localHolder is the LocalHolder of the key seed works out, as a key file would hold it, signing with zeros.
func localHolder(t *testing.T, seed string) *seal.LocalHolder {
	t.Helper()
	made, err := seal.NewLocalHolder(hex.AppendEncode(nil, nostrtest.SecretKey(seed)), zeros{})
	if err != nil {
		t.Fatal(err)
	}
	return made
}

// keyHolders are the holders a part may be given: the local one, and the fake tests give parts.
func keyHolders(t *testing.T, seed string) map[string]seal.KeyHolder {
	t.Helper()
	return map[string]seal.KeyHolder{"local": localHolder(t, seed), "fake": sealtest.NewHolder(seed)}
}

// signingSamples are events to sign: with no tags, with tags and text that needs escapes, addressable, and one that
// carries another author's key and an old ID and signature, which signing replaces.
func signingSamples() []nostr.Event {
	return []nostr.Event{
		{CreatedAt: 1700000000, Kind: 1, Content: "hello"},
		{CreatedAt: 1700000000, Kind: 1, Tags: [][]string{{"t", "x"}, {"e", "", "a relay"}},
			Content: "a \"quote\"\n<and> \u2028 \x00 𝄞 नमस्ते"},
		{CreatedAt: 0, Kind: 30402, Tags: [][]string{{"d", "item-1"}}},
		{PubKey: nostrtest.NewSigner("bob").PublicKey(), ID: "old", Sig: "old", Kind: 1},
	}
}

// Both holders sign events package nostr verifies, as the holder's key, leaving the event they're given as it was;
// and with the same key and auxiliary randomness each signs byte for byte as nostrtest's signer, which works on
// math/big, does.
func TestHoldersSignEventsNostrVerifies(t *testing.T) {
	reference := nostrtest.NewSigner("alice")
	for name, holder := range keyHolders(t, "alice") {
		t.Run(name, func(t *testing.T) {
			if holder.PublicKey() != reference.PublicKey() {
				t.Fatalf("PublicKey: got %s, want nostrtest's %s", holder.PublicKey(), reference.PublicKey())
			}
			for _, sample := range signingSamples() {
				given := sample
				given.Tags = slices.Clone(sample.Tags)
				signed, err := holder.Sign(context.Background(), given)
				if err != nil {
					t.Fatalf("Sign: %v", err)
				}
				if err := signed.Verify(); err != nil {
					t.Errorf("Verify: %v", err)
				}
				if signed.PubKey != holder.PublicKey() || signed.Tags == nil {
					t.Errorf("signed as %s with tags %v; want the holder's key and a list", signed.PubKey, signed.Tags)
				}
				if !reflect.DeepEqual(given, sample) {
					t.Errorf("the event given changed: %+v", given)
				}
				want, _ := reference.Sign(context.Background(), sample)
				if !reflect.DeepEqual(signed, want) {
					t.Errorf("signed %+v; nostrtest signs %+v", signed, want)
				}
			}
		})
	}
}

// The holders stop when the context has ended, signing and agreeing nothing.
func TestHoldersStopWhenTheContextHasEnded(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	bob := nostrtest.NewSigner("bob").PublicKey()
	for name, holder := range keyHolders(t, "alice") {
		if signed, err := holder.Sign(ctx, signingSamples()[0]); !errors.Is(err, context.Canceled) ||
			signed.Sig != "" {
			t.Errorf("%s: Sign gave %+v, %v; want context.Canceled", name, signed, err)
		}
		if _, err := holder.ConversationKey(ctx, bob); !errors.Is(err, context.Canceled) {
			t.Errorf("%s: ConversationKey gave %v; want context.Canceled", name, err)
		}
	}
}

// A local holder signs nothing without randomness: one given no reader at all isn't made, so a command finds out as
// it starts, not at its first signature; one whose reader has run out, or fails, is made and signs nothing.
func TestLocalHolderSignsNothingWithoutRandomness(t *testing.T) {
	key := hex.AppendEncode(nil, nostrtest.SecretKey("alice"))
	tests := []struct {
		name   string
		random io.Reader
		made   bool
	}{
		{"no reader", nil, false},
		{"a reader run out", bytes.NewReader(nil), true},
		{"a failing reader", failingReader{}, true},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			made, err := seal.NewLocalHolder(key, test.random)
			if !test.made {
				if !errors.Is(err, seal.NoRandomness) || made != nil {
					t.Fatalf("NewLocalHolder gave %v, %v; want no holder and NoRandomness", made, err)
				}
				return
			}
			if err != nil {
				t.Fatal(err)
			}
			if signed, err := made.Sign(context.Background(), signingSamples()[0]); !errors.Is(err,
				seal.NoRandomness) || signed.Sig != "" {
				t.Errorf("Sign gave %+v, %v; want NoRandomness", signed, err)
			}
		})
	}
}

// The fake agrees the conversation key a local holder of the other side agrees, and fails every call with the
// error a test gives it until it's given nil.
func TestFakeAgreesKeysAndFailsWhenTold(t *testing.T) {
	alice, bob := sealtest.NewHolder("alice"), localHolder(t, "bob")
	fromAlice, err := alice.ConversationKey(context.Background(), bob.PublicKey())
	if err != nil {
		t.Fatal(err)
	}
	payload, err := fromAlice.Encrypt("hello, bob", zeros{})
	if err != nil {
		t.Fatal(err)
	}
	toBob, err := bob.ConversationKey(context.Background(), alice.PublicKey())
	if err != nil {
		t.Fatal(err)
	}
	if text, err := toBob.Decrypt(payload); err != nil || text != "hello, bob" {
		t.Errorf("bob decrypts %q, %v", text, err)
	}
	if _, err := alice.ConversationKey(context.Background(), "not a key"); !errors.Is(err, seal.NotAPublicKey) {
		t.Errorf("a peer that isn't a key: got %v, want NotAPublicKey", err)
	}
	refused := errors.New("the holder is away")
	alice.FailWith(refused)
	if signed, err := alice.Sign(context.Background(), signingSamples()[0]); !errors.Is(err, refused) ||
		signed.Sig != "" {
		t.Errorf("Sign while failing: got %+v, %v", signed, err)
	}
	if _, err := alice.ConversationKey(context.Background(), bob.PublicKey()); !errors.Is(err, refused) {
		t.Errorf("ConversationKey while failing: got %v", err)
	}
	alice.FailWith(nil)
	if _, err := alice.Sign(context.Background(), signingSamples()[0]); err != nil {
		t.Errorf("Sign once told to stop failing: %v", err)
	}
}
