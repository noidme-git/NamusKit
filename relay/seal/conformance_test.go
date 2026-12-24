package seal_test

import (
	"bytes"
	"context"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/seal"
	"github.com/noidme-git/NamusKit/relay/seal/sealtest"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// The NIP-44 conformance fixture this module writes for the Swift kits to verify, and the kit's own, which it opens.
// With RELAY_CONFORMANCE_WRITE=1 and NOSTR_CONFORMANCE_DIR set, TestWriteConformanceNIP44 writes relay-go/nip44.json
// in that folder. With NOSTR_CONFORMANCE_DIR set, TestConformanceOpensTheKitsNIP44 checks namuskit-nostr/nip44.json
// there once the kit has written it. Otherwise both skip, and TestConformanceNIP44RoundTrip still builds the fixture
// and checks it, writing nothing.
//
// The file has the shape of the kit's nip44.json, but its keys give no secret key and no nsec: like
// relay-go/events.json, it names each person by the seed nostrtest works their key out from, which the kit's test
// support works out the same way. The seeds are public, and their keys protect nothing. Each payload's nonce is in
// the file, so the other side seals the text again and gets the same payload.

// The environment variables that turn the writing on and name the folder.
const (
	conformanceWriteVariable     = "RELAY_CONFORMANCE_WRITE"
	conformanceDirectoryVariable = "NOSTR_CONFORMANCE_DIR"
)

const (
	// longestTwoByteLength is the longest text NIP-44's two-byte length carries; longer text takes the six-byte one.
	longestTwoByteLength = 65535
	// longestSealed is how long a text the fixture seals: past the default limit, as the kit's sealing limits are, so
	// the six-byte length is in it. Opening keeps the default limits, so the check shows what a part opens without
	// changing them.
	longestSealed = 200_000
)

// conformanceNIP44 is nip44.json, from either side: the people's keys, the conversation keys two of them agree, and
// texts one seals for another.
type conformanceNIP44 struct {
	// Implementation names who wrote the file.
	Implementation string `json:"implementation"`
	// Keys are the people's keys, by their seeds.
	Keys map[string]conformanceKey `json:"keys"`
	// ConversationKeys are the keys pairs of them agree.
	ConversationKeys []conformanceAgreement `json:"conversationKeys"`
	// Payloads are the sealed texts.
	Payloads []conformancePayload `json:"payloads"`
}

// conformanceKey is a person's key: the public key in hex and as an npub and, in the kit's file only, the secret key
// in hex and as an nsec.
type conformanceKey struct {
	SecretKey string `json:"secretKey,omitempty"`
	PublicKey string `json:"publicKey"`
	NSec      string `json:"nsec,omitempty"`
	NPub      string `json:"npub"`
}

// conformanceAgreement is the conversation key, in hex, that one person's secret key agrees with another's public
// key, each person named by their seed.
type conformanceAgreement struct {
	PrivateKey      string `json:"privateKey"`
	PublicKey       string `json:"publicKey"`
	ConversationKey string `json:"conversationKey"`
}

// conformancePayload is a text the sender sealed for the recipient, and the nonce, in hex, it was sealed with.
type conformancePayload struct {
	Name      string `json:"name"`
	Sender    string `json:"sender"`
	Recipient string `json:"recipient"`
	Plaintext string `json:"plaintext"`
	Nonce     string `json:"nonce"`
	Payload   string `json:"payload"`
}

// conformanceAgreements are the pairs whose conversation keys the fixture gives, as whose secret key and whose
// public key: the two ways between two people, and one person with themself. The payloads take them in turn.
func conformanceAgreements() [][2]string {
	return [][2]string{{"alice", "bob"}, {"bob", "alice"}, {"alice", "alice"}}
}

// conformancePlaintext is a text the fixture seals, and its name.
type conformancePlaintext struct{ name, text string }

// conformancePlaintexts are the texts the fixture seals: each side of the padding's first steps, both ends of the
// two-byte length and the six-byte length past it, and text whose bytes aren't its characters.
func conformancePlaintexts() []conformancePlaintext {
	words := strings.Repeat("words of a long message, ", longestTwoByteLength/25+1)
	return []conformancePlaintext{
		{"one byte", "a"},
		{"32 bytes", strings.Repeat("b", 32)},
		{"33 bytes", strings.Repeat("c", 33)},
		{"256 bytes", strings.Repeat("d", 256)},
		{"257 bytes", strings.Repeat("e", 257)},
		{"longest two-byte length", words[:longestTwoByteLength]},
		{"shortest six-byte length", words[:longestTwoByteLength] + "."},
		{"100,000 bytes of four-byte characters", strings.Repeat("\U0001F984", 25_000)},
		{"text in Devanagari", "नमस्ते, यह एक परीक्षण है"},
		{"text with JSON's escapes", "quote \" backslash \\ slash / tab \t newline \n nul \x00 delete \x7f " +
			"line separator \u2028 byte order mark \ufeff less than < ampersand & clef 𝄞 end"},
		{"combining marks and joiners", "e\u0301 a\u0308 zero width joiner \u200d right to left \u202e mark"},
	}
}

// agreed is the conversation key the person of the seed private agrees with the public key peer.
func agreed(private, peer string) (seal.ConversationKey, error) {
	return sealtest.NewHolder(private).ConversationKey(context.Background(), peer)
}

// makeConformanceNIP44 is this module's fixture: the keys of alice and bob, their conversation keys, and every
// sample text sealed with a nonce from a reader that gives the same bytes on every run.
func makeConformanceNIP44(t *testing.T) conformanceNIP44 {
	t.Helper()
	fixture := conformanceNIP44{Implementation: "relay-go", Keys: map[string]conformanceKey{}}
	for _, name := range []string{"alice", "bob"} {
		publicKey := sealtest.NewHolder(name).PublicKey()
		npub, err := seal.EncodeNPub(publicKey)
		if err != nil {
			t.Fatalf("%s: EncodeNPub: %v", name, err)
		}
		fixture.Keys[name] = conformanceKey{PublicKey: publicKey, NPub: npub}
	}
	pairs := conformanceAgreements()
	for _, pair := range pairs {
		key, err := agreed(pair[0], fixture.Keys[pair[1]].PublicKey)
		if err != nil {
			t.Fatalf("%s with %s: ConversationKey: %v", pair[0], pair[1], err)
		}
		fixture.ConversationKeys = append(fixture.ConversationKeys, conformanceAgreement{
			PrivateKey: pair[0], PublicKey: pair[1], ConversationKey: hex.EncodeToString(seal.KeyBytes(key)),
		})
	}
	nonces := testkit.Random("nip44 conformance nonces")
	for index, sample := range conformancePlaintexts() {
		sender, recipient := pairs[index%len(pairs)][0], pairs[index%len(pairs)][1]
		nonce := make([]byte, 32)
		if _, err := io.ReadFull(nonces, nonce); err != nil {
			t.Fatal(err)
		}
		key, err := agreed(sender, fixture.Keys[recipient].PublicKey)
		if err != nil {
			t.Fatalf("%s: ConversationKey: %v", sample.name, err)
		}
		payload, err := key.WithLimits(seal.Limits{MaxEncrypted: longestSealed}).Encrypt(sample.text,
			bytes.NewReader(nonce))
		if err != nil {
			t.Fatalf("%s: Encrypt: %v", sample.name, err)
		}
		fixture.Payloads = append(fixture.Payloads, conformancePayload{
			Name: sample.name, Sender: sender, Recipient: recipient, Plaintext: sample.text,
			Nonce: hex.EncodeToString(nonce), Payload: payload,
		})
	}
	return fixture
}

// verifyConformanceNIP44 checks a fixture from either side, as Tools/nostr-conformance checks one with nostr-tools:
// each key is its seed's; each conversation key is the one both people agree; each payload opens to its text, and
// sealing the text with its nonce gives the payload again; and the texts reach both ends of the two-byte length and
// past it. It returns every way the fixture is wrong, joined, naming entries but never quoting texts or keys.
func verifyConformanceNIP44(fixture conformanceNIP44) error {
	var problems []error
	for name, key := range fixture.Keys {
		problems = append(problems, verifyConformanceKey(name, key))
	}
	publicKey := func(name string) (string, error) {
		key, ok := fixture.Keys[name]
		if !ok {
			return "", fmt.Errorf("no key for %q", name)
		}
		return key.PublicKey, nil
	}
	for _, agreement := range fixture.ConversationKeys {
		problems = append(problems, verifyConformanceAgreement(agreement, publicKey))
	}
	names := map[string]bool{}
	var lengths []int
	for _, payload := range fixture.Payloads {
		if names[payload.Name] {
			problems = append(problems, fmt.Errorf("two payloads called %q", payload.Name))
		}
		names[payload.Name] = true
		lengths = append(lengths, len(payload.Plaintext))
		problems = append(problems, verifyConformancePayload(payload, publicKey))
	}
	reaches := func(want func(int) bool) bool {
		for _, length := range lengths {
			if want(length) {
				return true
			}
		}
		return false
	}
	if !reaches(func(length int) bool { return length == 1 }) {
		problems = append(problems, errors.New("no one-byte text"))
	}
	if !reaches(func(length int) bool { return length == longestTwoByteLength }) {
		problems = append(problems, errors.New("no text of the longest two-byte length"))
	}
	if !reaches(func(length int) bool { return length > longestTwoByteLength }) {
		problems = append(problems, errors.New("no text of the six-byte length"))
	}
	return errors.Join(problems...)
}

// verifyConformanceKey checks that a person's key is the one their seed works out, in each form the fixture gives.
func verifyConformanceKey(name string, key conformanceKey) error {
	seed := sealtest.NewHolder(name)
	if key.PublicKey != seed.PublicKey() {
		return fmt.Errorf("%s: the public key isn't the seed's", name)
	}
	if read, err := seal.DecodeNPub(key.NPub); err != nil || read != key.PublicKey {
		return fmt.Errorf("%s: the npub isn't the public key's (%v)", name, err)
	}
	if key.SecretKey != "" && key.SecretKey != hex.EncodeToString(nostrtest.SecretKey(name)) {
		return fmt.Errorf("%s: the secret key isn't the seed's", name)
	}
	if key.NSec != "" {
		holder, err := seal.NewLocalHolder([]byte(key.NSec), zeros{})
		if err != nil || holder.PublicKey() != key.PublicKey {
			return fmt.Errorf("%s: the nsec isn't the seed's key (%v)", name, err)
		}
	}
	return nil
}

// verifyConformanceAgreement checks that both people agree the conversation key the fixture gives them.
func verifyConformanceAgreement(agreement conformanceAgreement, publicKey func(string) (string, error)) error {
	pair := agreement.PrivateKey + " with " + agreement.PublicKey
	for _, way := range [][2]string{{agreement.PrivateKey, agreement.PublicKey}, {agreement.PublicKey,
		agreement.PrivateKey}} {
		peer, err := publicKey(way[1])
		if err != nil {
			return fmt.Errorf("%s: %w", pair, err)
		}
		key, err := agreed(way[0], peer)
		if err != nil {
			return fmt.Errorf("%s: ConversationKey: %w", pair, err)
		}
		if hex.EncodeToString(seal.KeyBytes(key)) != agreement.ConversationKey {
			return fmt.Errorf("%s: %s agrees another key", pair, way[0])
		}
	}
	return nil
}

// verifyConformancePayload checks that a payload opens to its text within the default limits, and that sealing the
// text with its nonce gives the payload again.
func verifyConformancePayload(payload conformancePayload, publicKey func(string) (string, error)) error {
	sender, err := publicKey(payload.Sender)
	if err != nil {
		return fmt.Errorf("%s: %w", payload.Name, err)
	}
	recipient, err := publicKey(payload.Recipient)
	if err != nil {
		return fmt.Errorf("%s: %w", payload.Name, err)
	}
	opening, err := agreed(payload.Recipient, sender)
	if err != nil {
		return fmt.Errorf("%s: ConversationKey: %w", payload.Name, err)
	}
	text, err := opening.Decrypt(payload.Payload)
	if err != nil {
		return fmt.Errorf("%s: Decrypt: %w", payload.Name, err)
	}
	if text != payload.Plaintext {
		return fmt.Errorf("%s: opened to other text", payload.Name)
	}
	nonce, err := hex.DecodeString(payload.Nonce)
	if err != nil || len(nonce) != 32 {
		return fmt.Errorf("%s: the nonce isn't 32 bytes of hex", payload.Name)
	}
	sealing, err := agreed(payload.Sender, recipient)
	if err != nil {
		return fmt.Errorf("%s: ConversationKey: %w", payload.Name, err)
	}
	sealed, err := sealing.WithLimits(seal.Limits{MaxEncrypted: longestSealed}).Encrypt(payload.Plaintext,
		bytes.NewReader(nonce))
	if err != nil {
		return fmt.Errorf("%s: Encrypt: %w", payload.Name, err)
	}
	if sealed != payload.Payload {
		return fmt.Errorf("%s: sealing again with the nonce gives another payload", payload.Name)
	}
	return nil
}

// encodeConformanceNIP44 is a fixture as the file holds it.
func encodeConformanceNIP44(t *testing.T, fixture conformanceNIP44) []byte {
	t.Helper()
	var written bytes.Buffer
	encoder := json.NewEncoder(&written)
	encoder.SetEscapeHTML(false)
	encoder.SetIndent("", "  ")
	if err := encoder.Encode(fixture); err != nil {
		t.Fatal(err)
	}
	return written.Bytes()
}

// decodeConformanceNIP44 reads a fixture's file strictly: a key this type doesn't have, or one given twice, is refused.
func decodeConformanceNIP44(t *testing.T, data []byte) conformanceNIP44 {
	t.Helper()
	var read conformanceNIP44
	if err := strict.Decode(data, &read); err != nil {
		t.Fatalf("the file: %v", err)
	}
	return read
}

func TestConformanceNIP44RoundTrip(t *testing.T) {
	made := makeConformanceNIP44(t)
	read := decodeConformanceNIP44(t, encodeConformanceNIP44(t, made))
	if !reflect.DeepEqual(read, made) {
		t.Error("the fixture reads back as another")
	}
	if err := verifyConformanceNIP44(read); err != nil {
		t.Error(err)
	}
	if again := makeConformanceNIP44(t); !reflect.DeepEqual(again, made) {
		t.Error("the fixture is another each time it's made")
	}
}

// The check passes the fixture as made, and with keys as the kit writes them, but refuses a fixture changed in any
// part it checks, so a fixture it passes is right in every one.
func TestConformanceNIP44CheckRefusesChanges(t *testing.T) {
	bob := sealtest.NewHolder("bob").PublicKey()
	withKey := func(change func(*conformanceKey)) func(*conformanceNIP44) {
		return func(fixture *conformanceNIP44) {
			key := fixture.Keys["alice"]
			change(&key)
			fixture.Keys["alice"] = key
		}
	}
	tests := []struct {
		name   string
		change func(*conformanceNIP44)
		passes bool
	}{
		{"as made", func(*conformanceNIP44) {}, true},
		{"with secret keys and nsecs, as the kit writes them", func(fixture *conformanceNIP44) {
			for name, key := range fixture.Keys {
				key.SecretKey = hex.EncodeToString(nostrtest.SecretKey(name))
				key.NSec = seal.EncodeNSec(nostrtest.SecretKey(name))
				fixture.Keys[name] = key
			}
		}, true},
		{"another public key", withKey(func(key *conformanceKey) { key.PublicKey = bob }), false},
		{"another key's npub", withKey(func(key *conformanceKey) { key.NPub, _ = seal.EncodeNPub(bob) }), false},
		{"another secret key", withKey(func(key *conformanceKey) {
			key.SecretKey = hex.EncodeToString(nostrtest.SecretKey("bob"))
		}), false},
		{"another key's nsec", withKey(func(key *conformanceKey) {
			key.NSec = seal.EncodeNSec(nostrtest.SecretKey("bob"))
		}), false},
		{"another conversation key", func(fixture *conformanceNIP44) {
			fixture.ConversationKeys[0].ConversationKey = fixture.ConversationKeys[2].ConversationKey
		}, false},
		{"an agreement with no key", func(fixture *conformanceNIP44) {
			fixture.ConversationKeys[0].PublicKey = "carol"
		}, false},
		{"another payload", func(fixture *conformanceNIP44) {
			fixture.Payloads[0].Payload = fixture.Payloads[3].Payload
		}, false},
		{"another text", func(fixture *conformanceNIP44) { fixture.Payloads[1].Plaintext += "!" }, false},
		{"another nonce", func(fixture *conformanceNIP44) {
			fixture.Payloads[2].Nonce = strings.Repeat("00", 32)
		}, false},
		{"a short nonce", func(fixture *conformanceNIP44) { fixture.Payloads[2].Nonce = "00" }, false},
		{"a sender with no key", func(fixture *conformanceNIP44) { fixture.Payloads[0].Sender = "carol" }, false},
		{"two payloads of one name", func(fixture *conformanceNIP44) {
			fixture.Payloads[1].Name = fixture.Payloads[0].Name
		}, false},
		{"no six-byte length", func(fixture *conformanceNIP44) {
			var kept []conformancePayload
			for _, payload := range fixture.Payloads {
				if len(payload.Plaintext) <= longestTwoByteLength {
					kept = append(kept, payload)
				}
			}
			fixture.Payloads = kept
		}, false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			fixture := makeConformanceNIP44(t)
			test.change(&fixture)
			err := verifyConformanceNIP44(fixture)
			if test.passes && err != nil {
				t.Errorf("refused: %v", err)
			}
			if !test.passes && err == nil {
				t.Error("passed")
			}
		})
	}
}

func TestWriteConformanceNIP44(t *testing.T) {
	folder := os.Getenv(conformanceDirectoryVariable)
	if os.Getenv(conformanceWriteVariable) != "1" || folder == "" {
		t.Skipf("set %s=1 and %s to write relay-go/nip44.json", conformanceWriteVariable,
			conformanceDirectoryVariable)
	}
	file := filepath.Join(folder, "relay-go", "nip44.json")
	if err := os.MkdirAll(filepath.Dir(file), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(file, encodeConformanceNIP44(t, makeConformanceNIP44(t)), 0o644); err != nil {
		t.Fatal(err)
	}
	data, err := os.ReadFile(file)
	if err != nil {
		t.Fatal(err)
	}
	if err := verifyConformanceNIP44(decodeConformanceNIP44(t, data)); err != nil {
		t.Error(err)
	}
}

func TestConformanceOpensTheKitsNIP44(t *testing.T) {
	folder := os.Getenv(conformanceDirectoryVariable)
	if folder == "" {
		t.Skipf("set %s to open namuskit-nostr/nip44.json", conformanceDirectoryVariable)
	}
	data, err := os.ReadFile(filepath.Join(folder, "namuskit-nostr", "nip44.json"))
	if errors.Is(err, fs.ErrNotExist) {
		t.Skip("the kit hasn't written namuskit-nostr/nip44.json")
	}
	if err != nil {
		t.Fatal(err)
	}
	fixture := decodeConformanceNIP44(t, data)
	if fixture.Implementation != "NamusKitNostr" {
		t.Errorf("written by %q; want the kit's", fixture.Implementation)
	}
	if err := verifyConformanceNIP44(fixture); err != nil {
		t.Error(err)
	}
}
