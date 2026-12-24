package seal_test

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"reflect"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/seal"
)

// NIP-19's own examples (github.com/nostr-protocol/nips, 19.md): two public keys, each in hex and as an npub, and a
// secret key in hex, the first public key's. Its nsec is given by the SHA-256 of its text: the layout tests refuse an
// nsec anywhere in the tree, NIP-19's published example too, so the tests make it from the hex as they run.
const (
	nip19PublicKey      = "7e7e9c42a91bfef19fa929e5fda1b72e0ebc1a4c1141673e2794234d86addf4e"
	nip19NPub           = "npub10elfcs4fr0l0r8af98jlmgdh9c8tcxjvz9qkw038js35mp4dma8qzvjptg"
	nip19OtherPublicKey = "3bf0c63fcb93463407af97a5e5ee64fa883d107ef9e558472c4eb9aaaefa459d"
	nip19OtherNPub      = "npub180cvv07tjdrrgpa0j7j7tmnyl2yr6yr7l8j4s3evf6u64th6gkwsyjh6w6"
	nip19SecretKey      = "67dea2ed018072d675f5415ecfaed7d2597555e202d85b3d65ea4e58d2d92ffa"
	nip19NSecSHA256     = "fa1ccdeec8175c634b4e9e29a985c02cd9e57dc9a26ebd15890b66a7a446f8eb"
)

// nip19NSec is NIP-19's example nsec, made from its secret key and checked against the example's SHA-256.
func nip19NSec(t *testing.T) string {
	t.Helper()
	nsec := seal.EncodeNSec(unhex(t, nip19SecretKey))
	if sum := sha256.Sum256([]byte(nsec)); hex.EncodeToString(sum[:]) != nip19NSecSHA256 {
		t.Fatalf("the nsec made has SHA-256 %x; NIP-19's example has %s", sum, nip19NSecSHA256)
	}
	return nsec
}

// The pointers' vectors: each string was made with nostr-tools 2.26.1's bech32 (github.com/nbd-wtf/nostr-tools,
// released into the public domain under the Unlicense), with its entries in type order, and decoded by nostr-tools
// into the values given here. nostr-tools writes its own entries in the opposite order, which reads the same.
const (
	alicePublicKey = "89204eba7be17b1415d13b3a7b6718a2b356d0fea7fd139d1acd46e888f69601"
	pointedEventID = "eeaf6019d3539958822e623fa80fea5459003a6d9bfbf79014b01fd9bb11d46b"
	firstRelay     = "wss://relay.example.com"
	secondRelay    = "wss://relay.example.org"
)

func TestNPubMeetsNIP19sExamples(t *testing.T) {
	for _, example := range []struct{ publicKey, npub string }{
		{nip19PublicKey, nip19NPub}, {nip19OtherPublicKey, nip19OtherNPub},
	} {
		if got, err := seal.EncodeNPub(example.publicKey); err != nil || got != example.npub {
			t.Errorf("EncodeNPub(%s): got %s, %v; want %s", example.publicKey, got, err, example.npub)
		}
		if got, err := seal.DecodeNPub(example.npub); err != nil || got != example.publicKey {
			t.Errorf("DecodeNPub(%s): got %s, %v; want %s", example.npub, got, err, example.publicKey)
		}
		if got, err := seal.DecodeNPub(strings.ToUpper(example.npub)); err != nil || got != example.publicKey {
			t.Errorf("DecodeNPub in capitals: got %s, %v", got, err)
		}
	}
}

// What isn't an npub is refused, for its reason.
func TestDecodeNPubRefuses(t *testing.T) {
	changed := []byte(nip19NPub)
	changed[10] = 'q'
	tests := []struct {
		name, text string
		want       error
	}{
		{"mixed case", "NPUB" + nip19NPub[4:], seal.NotBech32},
		// U+212A, the Kelvin sign, is a capital whose small letter is ASCII's k, which bech32 has.
		{"a character outside ASCII", strings.Replace(strings.ToUpper(nip19NPub), "K", "\u212a", 1),
			seal.NotBech32},
		{"a changed character", string(changed), seal.NotBech32},
		{"a character bech32 hasn't", "npub1b" + nip19NPub[6:], seal.NotBech32},
		{"no separator", "npub", seal.NotBech32},
		{"empty", "", seal.NotBech32},
		{"a space", "npub1 0elfcs4fr0l0r8af", seal.NotBech32},
		{"longer than 5,000 characters", "npub1" + strings.Repeat("q", 5000), seal.NotBech32},
		{"an nsec", nip19NSec(t), seal.WrongForm},
		{"31 bytes", "npub1yp8t57lp0v2pt5fm8fakwx9zkdtdpl48l5fe6xkdgm5g3a5kqyfltzqr", seal.NotAPublicKey},
	}
	for _, test := range tests {
		if got, err := seal.DecodeNPub(test.text); !errors.Is(err, test.want) || got != "" {
			t.Errorf("%s: got %q, %v; want %v", test.name, got, err, test.want)
		}
	}
	if _, err := seal.EncodeNPub(strings.Repeat("f", 64)); !errors.Is(err, seal.NotAPublicKey) {
		t.Errorf("EncodeNPub of a key with no point: got %v, want NotAPublicKey", err)
	}
}

// A key file may hold the key as NIP-19's nsec, as well as in hex; an npub there isn't a secret key, and a refusal
// never quotes what the file holds.
func TestNewLocalHolderReadsNIP19sNSec(t *testing.T) {
	nsec := nip19NSec(t)
	for _, key := range []string{nsec, nsec + "\n", nip19SecretKey} {
		holder, err := seal.NewLocalHolder([]byte(key), bytes.NewReader(nil))
		if err != nil || holder.PublicKey() != nip19PublicKey {
			t.Errorf("NewLocalHolder(%q): got %v, %v; want the key of %s", key, holder, err, nip19PublicKey)
		}
	}
	changed := []byte(nsec)
	changed[12] = 'q'
	for _, key := range []string{nip19NPub, string(changed), "nsec1", "NSEC" + nsec[4:]} {
		holder, err := seal.NewLocalHolder([]byte(key), bytes.NewReader(nil))
		if !errors.Is(err, seal.NotASecretKey) || holder != nil {
			t.Errorf("NewLocalHolder(%q): got %v, %v; want NotASecretKey", key, holder, err)
		}
		if err != nil && len(key) > 20 && strings.Contains(err.Error(), key[5:20]) {
			t.Errorf("the refusal quotes the key: %v", err)
		}
	}
}

// kind is a pointer to a kind, for EventPointer.
func kind(k nostr.Kind) *nostr.Kind {
	return &k
}

func TestEventPointersMeetNostrToolsVectors(t *testing.T) {
	tests := []struct {
		name, nevent string
		pointer      seal.EventPointer
	}{
		{"an ID alone", "nevent1qqswatmqr8f48x2csghxy0agpl49gkgq8fkeh7lhjq2tq87ehvgag6crqnthz",
			seal.EventPointer{ID: pointedEventID}},
		{"relays, an author and a kind",
			"nevent1qqswatmqr8f48x2csghxy0agpl49gkgq8fkeh7lhjq2tq87ehvgag6cpzamhxue69uhhyetvv9ujuetcv9khqmr99e3k7mgp" +
				"zamhxue69uhhyetvv9ujuetcv9khqmr99ehhyeczyzyjqn4600shk9q46yan57m8rz3tx4ksl6nl6yuartx5d6yg76tqzqcyqqqq" +
				"qqgclsk68",
			seal.EventPointer{ID: pointedEventID, Relays: []string{firstRelay, secondRelay}, Author: alicePublicKey,
				Kind: kind(1)}},
		{"kind 0, which is a kind given", "nevent1qqswatmqr8f48x2csghxy0agpl49gkgq8fkeh7lhjq2tq87ehvgag6crqsqqqqqqlyn6uh",
			seal.EventPointer{ID: pointedEventID, Kind: kind(0)}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got, err := seal.EncodeNEvent(test.pointer); err != nil || got != test.nevent {
				t.Errorf("EncodeNEvent: got %s, %v; want %s", got, err, test.nevent)
			}
			if got, err := seal.DecodeNEvent(test.nevent); err != nil || !reflect.DeepEqual(got, test.pointer) {
				t.Errorf("DecodeNEvent: got %+v, %v; want %+v", got, err, test.pointer)
			}
		})
	}
	toolsOrder := "nevent1qvzqqqqqqypzpzfqf6a8hctmzs2azwe60dn33g4n2mg0aflazww34n2xazy0d9spqythwumn8ghj7un9d3shjtn90psk6u" +
		"rvv5hxxmmdqythwumn8ghj7un9d3shjtn90psk6urvv5hx7un8qqswatmqr8f48x2csghxy0agpl49gkgq8fkeh7lhjq2tq87ehvgag6ct689r0"
	if got, err := seal.DecodeNEvent(toolsOrder); err != nil || !reflect.DeepEqual(got, tests[1].pointer) {
		t.Errorf("nostr-tools' own nevent: got %+v, %v; want %+v", got, err, tests[1].pointer)
	}
}

func TestAddressPointersMeetNostrToolsVectors(t *testing.T) {
	address := func(k nostr.Kind, identifier string) nostr.Address {
		return nostr.Address{Kind: k, PubKey: alicePublicKey, Identifier: identifier}
	}
	tests := []struct {
		name, naddr string
		pointer     seal.AddressPointer
	}{
		{"an addressable event and a relay",
			"naddr1qqrxjar9d5knzqghwaehxw309aex2mrp0yhx27rpd4cxcefwvdhk6q3q3ysyawnmu9a3g9w38va8kecc52e4d5875l7388g6e4r" +
				"w3z8kjcqsxpqqqpmvy8n20n8",
			seal.AddressPointer{Address: address(30402, "item-1"), Relays: []string{firstRelay}}},
		{"a replaceable event, its d empty",
			"naddr1qqqqygyfyp8t57lp0v2pt5fm8fakwx9zkdtdpl48l5fe6xkdgm5g3a5kqypsgqqqyugq6fxla4",
			seal.AddressPointer{Address: address(10000, "")}},
		{"a d in Devanagari, and two relays",
			"naddr1qqtwpf9vuzjtlc9yjhs2tr0q5jcwpfvq9hs2tfcpzamhxue69uhhyetvv9ujuetcv9khqmr99e3k7mgpzamhxue69uhhyetvv9u" +
				"juetcv9khqmr99ehhyeczyzyjqn4600shk9q46yan57m8rz3tx4ksl6nl6yuartx5d6yg76tqzqcyqqq823c4zsvqq",
			seal.AddressPointer{Address: address(30023, "बिक्री-१"), Relays: []string{firstRelay, secondRelay}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got, err := seal.EncodeNAddr(test.pointer); err != nil || got != test.naddr {
				t.Errorf("EncodeNAddr: got %s, %v; want %s", got, err, test.naddr)
			}
			if got, err := seal.DecodeNAddr(test.naddr); err != nil || !reflect.DeepEqual(got, test.pointer) {
				t.Errorf("DecodeNAddr: got %+v, %v; want %+v", got, err, test.pointer)
			}
		})
	}
	toolsOrder := "naddr1qvzqqqrkcgpzpzfqf6a8hctmzs2azwe60dn33g4n2mg0aflazww34n2xazy0d9spqythwumn8ghj7un9d3shjtn90psk6ur" +
		"vv5hxxmmdqqrxjar9d5knzj9atjl"
	if got, err := seal.DecodeNAddr(toolsOrder); err != nil || !reflect.DeepEqual(got, tests[0].pointer) {
		t.Errorf("nostr-tools' own naddr: got %+v, %v; want %+v", got, err, tests[0].pointer)
	}
}

// Entries of a type NIP-19 doesn't name are read past, as it says. The rest of what nostr-tools refuses is refused,
// and, more strictly than nostr-tools, an entry it takes only the first of, given twice, a kind NIP-01 hasn't, an
// address no event has, and a relay that isn't UTF-8.
func TestPointersReadPastUnknownEntriesAndRefuseTheRest(t *testing.T) {
	if got, err := seal.DecodeNEvent("nevent1qqswatmqr8f48x2csghxy0agpl49gkgq8fkeh7lhjq2tq87ehvgag6cfqa5kwmn0wfjkgqghwaehx" +
		"w309aex2mrp0yhx27rpd4cxcefwvdhk6qlspc5"); err != nil ||
		!reflect.DeepEqual(got, seal.EventPointer{ID: pointedEventID, Relays: []string{firstRelay}}) {
		t.Errorf("an nevent with an unknown entry: got %+v, %v", got, err)
	}
	if got, err := seal.DecodeNAddr("naddr1qupqplcqqe5hgetd95csygyfyp8t57lp0v2pt5fm8fakwx9zkdtdpl48l5fe6xkdgm5g3a5kqypsgq" +
		"qqwmpqm650mk"); err != nil || got.Address.Identifier != "item-1" || got.Address.Kind != 30402 {
		t.Errorf("an naddr with an unknown entry: got %+v, %v", got, err)
	}
	events := map[string]string{
		"two IDs":            "nevent1qqswatmqr8f48x2csghxy0agpl49gkgq8fkeh7lhjq2tq87ehvgag6cqyzyjqn4600shk9q46yan57m8rz3tx4ksl6nl6yuartx5d6yg76tqz6uqh5a",
		"two kinds":          "nevent1qqswatmqr8f48x2csghxy0agpl49gkgq8fkeh7lhjq2tq87ehvgag6crqsqqqqqpqvzqqqqqqu47jpqv",
		"an ID a byte short": "nevent1qq067cqe6dfejkyz9e3rl2q0af29jqp6dkdlhauszjcplkdmz82xk4h8yts",
		"an author a byte short": "nevent1qqswatmqr8f48x2csghxy0agpl49gkgq8fkeh7lhjq2tq87ehvgag6czrusyawnmu9a3g9w38va8ke" +
			"cc52e4d5875l7388g6e4rw3z8kjcqsm2j2fu",
		"a kind past 65,535": "nevent1qqswatmqr8f48x2csghxy0agpl49gkgq8fkeh7lhjq2tq87ehvgag6crqsqqzqqq5uk82d",
		"no ID":              "nevent1qythwumn8ghj7un9d3shjtn90psk6urvv5hxxmmdthjfn5",
		"an entry cut short": "nevent1qqswatmqr8f48x2csghxy0agpl49gkgqdj9gjg",
	}
	for name, text := range events {
		if got, err := seal.DecodeNEvent(text); !errors.Is(err, seal.BadPointer) {
			t.Errorf("nevent with %s: got %+v, %v; want BadPointer", name, got, err)
		}
	}
	addresses := map[string]string{
		"no author":               "naddr1qqrxjar9d5knzqcyqqq8dssv0q2sm",
		"no kind":                 "naddr1qqrxjar9d5knzq3q3ysyawnmu9a3g9w38va8kecc52e4d5875l7388g6e4rw3z8kjcqspsracm",
		"a regular kind":          "naddr1qqrxjar9d5knzq3q3ysyawnmu9a3g9w38va8kecc52e4d5875l7388g6e4rw3z8kjcqsxpqqqqqqzxdg4ug",
		"a relay that isn't text": "naddr1qqrxjar9d5knzqgzlllqygyfyp8t57lp0v2pt5fm8fakwx9zkdtdpl48l5fe6xkdgm5g3a5kqypsgqqqwmpq4gm0l6",
	}
	for name, text := range addresses {
		if got, err := seal.DecodeNAddr(text); !errors.Is(err, seal.BadPointer) {
			t.Errorf("naddr with %s: got %+v, %v; want BadPointer", name, got, err)
		}
	}
	if _, err := seal.DecodeNAddr(nip19NPub); !errors.Is(err, seal.WrongForm) {
		t.Errorf("an npub read as an naddr: got %v, want WrongForm", err)
	}
	if _, err := seal.DecodeNEvent(nip19NPub); !errors.Is(err, seal.WrongForm) {
		t.Errorf("an npub read as an nevent: got %v, want WrongForm", err)
	}
}

// What can't be written as a pointer isn't: an ID or an author that isn't 64 lowercase hex digits, a kind NIP-01
// hasn't, a relay longer than an entry holds, and an address no event has.
func TestEncodePointersRefuses(t *testing.T) {
	longRelay := "wss://" + strings.Repeat("a", 250)
	events := map[string]seal.EventPointer{
		"no ID":              {},
		"an ID in capitals":  {ID: strings.ToUpper(pointedEventID)},
		"a short author":     {ID: pointedEventID, Author: alicePublicKey[2:]},
		"a kind past 65,535": {ID: pointedEventID, Kind: kind(65536)},
		"a long relay":       {ID: pointedEventID, Relays: []string{longRelay}},
	}
	for name, pointer := range events {
		if got, err := seal.EncodeNEvent(pointer); !errors.Is(err, seal.BadPointer) || got != "" {
			t.Errorf("nevent with %s: got %q, %v; want BadPointer", name, got, err)
		}
	}
	addresses := map[string]seal.AddressPointer{
		"a regular kind": {Address: nostr.Address{Kind: 1, PubKey: alicePublicKey}},
		"a replaceable kind with a d": {Address: nostr.Address{Kind: 10000, PubKey: alicePublicKey,
			Identifier: "x"}},
		"no author":    {Address: nostr.Address{Kind: 30402, Identifier: "item-1"}},
		"a long relay": {Address: nostr.Address{Kind: 30402, PubKey: alicePublicKey}, Relays: []string{longRelay}},
		"a d longer than an entry holds": {Address: nostr.Address{Kind: 30402, PubKey: alicePublicKey,
			Identifier: strings.Repeat("d", 256)}},
	}
	for name, pointer := range addresses {
		if got, err := seal.EncodeNAddr(pointer); !errors.Is(err, seal.BadPointer) || got != "" {
			t.Errorf("naddr with %s: got %q, %v; want BadPointer", name, got, err)
		}
	}
}

// A pointer is written only when it fits the 5,000 characters its form's decoder reads: with relays of an entry's
// 255 bytes each, a pointer either reads back as itself or isn't written, for any number of them. Eleven such relays
// fit in either form, beside an ID, an author and a kind or an address; twelve don't.
func TestPointersWriteOnlyWhatTheyRead(t *testing.T) {
	relay := "wss://" + strings.Repeat("r", 249)
	var relays []string
	for count := range 21 {
		if count > 0 {
			relays = append(relays, relay)
		}
		event := seal.EventPointer{ID: pointedEventID, Relays: relays, Author: alicePublicKey, Kind: kind(1)}
		if text, err := seal.EncodeNEvent(event); err == nil {
			if got, err := seal.DecodeNEvent(text); err != nil || !reflect.DeepEqual(got, event) {
				t.Errorf("nevent with %d relays (%d characters) reads back as %+v, %v", count, len(text), got, err)
			}
		} else if !errors.Is(err, seal.BadPointer) || count < 12 {
			t.Errorf("nevent with %d relays: %v", count, err)
		}
		address := seal.AddressPointer{Address: nostr.Address{Kind: 30402, PubKey: alicePublicKey,
			Identifier: "item-1"}, Relays: relays}
		if text, err := seal.EncodeNAddr(address); err == nil {
			if got, err := seal.DecodeNAddr(text); err != nil || !reflect.DeepEqual(got, address) {
				t.Errorf("naddr with %d relays (%d characters) reads back as %+v, %v", count, len(text), got, err)
			}
		} else if !errors.Is(err, seal.BadPointer) || count < 12 {
			t.Errorf("naddr with %d relays: %v", count, err)
		}
	}
}

// A holder prints no key with any verb, alone, as a KeyHolder, or inside a struct, in an exported field or not: not
// in hex, as bytes, or as an nsec, which this package never writes.
func TestHoldersPrintNoKey(t *testing.T) {
	nsec := nip19NSec(t)
	holder, err := seal.NewLocalHolder([]byte(nsec), bytes.NewReader(nil))
	if err != nil {
		t.Fatal(err)
	}
	var asSeam seal.KeyHolder = holder
	held := struct {
		Holder *seal.LocalHolder
		seam   seal.KeyHolder
		inner  *seal.LocalHolder
	}{holder, asSeam, holder}
	secret, _ := hex.DecodeString(nip19SecretKey)
	secretBytes := fmt.Sprint(secret[:4])
	for _, format := range []string{"%v", "%+v", "%#v", "%s", "%x", "%X", "%q", "%d", "%p"} {
		for _, value := range []any{holder, asSeam, held, &held} {
			text := strings.ToLower(fmt.Sprintf(format, value))
			for _, part := range []string{nip19SecretKey[:16], nsec[5:20], secretBytes[1 : len(secretBytes)-1]} {
				if strings.Contains(text, part) {
					t.Errorf("%s of %T prints the key: %s", format, value, text)
				}
			}
		}
	}
	if got := fmt.Sprint(holder); got != "seal.LocalHolder(redacted)" {
		t.Errorf("a holder prints as %q", got)
	}
}
