package wrap_test

import (
	"errors"
	"reflect"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/seal"
	"github.com/noidme-git/NamusKit/relay/seal/sealtest"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/wrap"
)

// These helpers build gift wraps layer by layer, from parts a test chooses, as Mailbox.Wrap builds them, so a test
// can forge any layer with real keys and real encryption.

// encrypted is text encrypted from holder's key to the key to, as a layer's content.
func encrypted(t *testing.T, holder seal.KeyHolder, to string, text []byte) string {
	t.Helper()
	key, err := holder.ConversationKey(t.Context(), to)
	if err != nil {
		t.Fatal(err)
	}
	payload, err := key.WithLimits(seal.Limits{MaxEncrypted: 1 << 20}).Encrypt(string(text), testkit.Random("layers"))
	if err != nil {
		t.Fatal(err)
	}
	return payload
}

// sealOf is the JSON of the seal signer signs around rumorJSON for the key to: kind 13, no tags, and the rumor
// encrypted from signer's key to to, as change leaves it before it's signed.
func sealOf(t *testing.T, signer seal.KeyHolder, to string, rumorJSON []byte, change func(*nostr.Event)) []byte {
	t.Helper()
	unsigned := nostr.Event{CreatedAt: testNow.Unix(), Kind: 13, Tags: [][]string{},
		Content: encrypted(t, signer, to, rumorJSON)}
	change(&unsigned)
	signed, err := signer.Sign(t.Context(), unsigned)
	if err != nil {
		t.Fatal(err)
	}
	raw, _ := signed.MarshalJSON()
	return raw
}

// unchanged leaves a seal as sealOf makes it.
func unchanged(*nostr.Event) {}

// altered is the JSON of the event in raw after change, which comes after its signature, so the signature isn't
// remade.
func altered(t *testing.T, raw []byte, change func(*nostr.Event)) []byte {
	t.Helper()
	event, err := nostr.ParseEvent(raw)
	if err != nil {
		t.Fatal(err)
	}
	change(&event)
	changed, _ := event.MarshalJSON()
	return changed
}

// otherHexDigit is a lowercase hex digit other than digit.
func otherHexDigit(digit byte) string {
	if digit == '0' {
		return "1"
	}
	return "0"
}

// giftWrap wraps sealJSON for the key to, under the one-time key of the seed "one time".
func giftWrap(t *testing.T, to string, sealJSON []byte) nostr.Event {
	t.Helper()
	oneTime := sealtest.NewHolder("one time")
	wrapped, err := oneTime.Sign(t.Context(), nostr.Event{CreatedAt: testNow.Unix(), Kind: 1059,
		Tags: [][]string{{"p", to}}, Content: encrypted(t, oneTime, to, sealJSON)})
	if err != nil {
		t.Fatal(err)
	}
	return wrapped
}

func TestUnwrapChecksTheSealItsSenderSigned(t *testing.T) {
	alice, mallory := sealtest.NewHolder("alice"), sealtest.NewHolder("mallory")
	bob := sealtest.NewHolder("bob").PublicKey()
	rumor := sent(alice.PublicKey(), bob, "Meet at noon")
	fromAlice := rumor.MarshalRumor()
	madeByAlice := sealOf(t, alice, bob, fromAlice, unchanged)

	tests := []struct {
		name     string
		sealJSON []byte
		want     error // nil: it opens
	}{
		{"as its sender made it", madeByAlice, nil},
		{"signed by another key around the sender's rumor", sealOf(t, mallory, bob, fromAlice, unchanged),
			wrap.NotTheSender},
		{"with a signature that isn't its signer's", altered(t, madeByAlice, func(e *nostr.Event) {
			e.Sig = otherHexDigit(e.Sig[0]) + e.Sig[1:]
		}), nostr.BadSignature},
		{"changed after it was signed", altered(t, madeByAlice, func(e *nostr.Event) { e.CreatedAt-- }),
			nostr.WrongID},
		{"of another kind", sealOf(t, alice, bob, fromAlice, func(e *nostr.Event) { e.Kind = 14 }), wrap.NotASeal},
		{"with tags", sealOf(t, alice, bob, fromAlice, func(e *nostr.Event) { e.Tags = [][]string{{"p", bob}} }),
			wrap.NotASeal},
		{"that isn't an event", []byte(`{"kind":13}`), wrap.NotASeal},
		{"holding no rumor", sealOf(t, alice, bob, []byte(`{"content":"no author"}`), unchanged), wrap.NotARumor},
		{"encrypted by another key than its signer's", sealOf(t, alice, bob, fromAlice, func(e *nostr.Event) {
			e.Content = encrypted(t, mallory, bob, fromAlice)
		}), seal.AuthenticationFailed},
	}
	bobs := newMailbox("bob", testkit.Random("opening"))
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			opened, err := bobs.Unwrap(t.Context(), giftWrap(t, bob, test.sealJSON))
			if test.want != nil {
				if !errors.Is(err, test.want) {
					t.Errorf("got %v, want %v", err, test.want)
				}
				return
			}
			if err != nil {
				t.Fatal(err)
			}
			if signed, _ := nostr.ParseEvent(test.sealJSON); !reflect.DeepEqual(opened.Seal, signed) {
				t.Errorf("seal:\n got %#v\nwant the one its sender signed, %#v", opened.Seal, signed)
			}
			if !reflect.DeepEqual(opened.Rumor, rumor) {
				t.Errorf("rumor:\n got %#v\nwant %#v", opened.Rumor, rumor)
			}
		})
	}
}
