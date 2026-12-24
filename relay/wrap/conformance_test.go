package wrap_test

import (
	"bytes"
	"context"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/seal"
	"github.com/noidme-git/NamusKit/relay/seal/sealtest"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/wrap"
)

// The gift-wrap conformance fixture this module writes for the Swift kits to check, and the kit's own, which it
// opens. With RELAY_CONFORMANCE_WRITE=1 and NOSTR_CONFORMANCE_DIR set, TestWriteConformanceGiftWraps writes
// relay-go/gift-wraps.json in that folder. With NOSTR_CONFORMANCE_DIR set, TestConformanceOpensTheKitsGiftWraps opens
// namuskit-nostr/gift-wraps.json there once the kit has written it. Otherwise both skip, and
// TestConformanceGiftWrapsRoundTrip still builds the fixture and checks it, writing nothing.
//
// The file has the shape of the kit's gift-wraps.json, but, like relay-go/nip44.json, its keys give no secret key and
// no nsec: it names each person by the seed nostrtest works their key out from, which the kit's test support works
// out the same way. The seeds are public, and their keys protect nothing. Each wrap and rumor is the exact JSON text
// this module wrote, and every seal and wrap is dated within dateSpread seconds before now.

// The environment variables that turn the writing on and name the folder.
const (
	conformanceWriteVariable     = "RELAY_CONFORMANCE_WRITE"
	conformanceDirectoryVariable = "NOSTR_CONFORMANCE_DIR"
)

const (
	// longestTwoByteLength is the longest text NIP-44's two-byte length carries; a longer seal takes the six-byte one.
	longestTwoByteLength = 65535
	// conformanceSealing is how long a text the fixture's wraps seal in one layer: past the default, as the kit's
	// conformance sealing limit is, so a seal of the six-byte length is in it. Opening keeps the default limits, so
	// the check shows what a relay opens without changing them.
	conformanceSealing = 200_000
)

// conformanceGiftWraps is gift-wraps.json, from either side: the people's keys, when the wraps were made, how far
// before then their dates may be, and the wraps with the rumor each holds.
type conformanceGiftWraps struct {
	// Implementation names who wrote the file.
	Implementation string `json:"implementation"`
	// Keys are the people's keys, by their seeds.
	Keys map[string]conformanceKey `json:"keys"`
	// Now is when the wraps were made, in seconds since 1970 began.
	Now int64 `json:"now"`
	// DateSpread is how many seconds before Now a seal's or a wrap's date may be.
	DateSpread int64 `json:"dateSpread"`
	// Wraps are the gift wraps.
	Wraps []conformanceWrap `json:"wraps"`
}

// conformanceKey is a person's key: the public key in hex and as an npub and, in the kit's file only, the secret key
// in hex and as an nsec.
type conformanceKey struct {
	SecretKey string `json:"secretKey,omitempty"`
	PublicKey string `json:"publicKey"`
	NSec      string `json:"nsec,omitempty"`
	NPub      string `json:"npub"`
}

// conformanceWrap is a gift wrap the sender made for the recipient, each named by their seed, as its JSON text, and
// the rumor inside as its sender wrote it.
type conformanceWrap struct {
	Name      string `json:"name"`
	Sender    string `json:"sender"`
	Recipient string `json:"recipient"`
	Wrap      string `json:"wrap"`
	Rumor     string `json:"rumor"`
}

// conformanceMessage is a message the fixture wraps, its name, and whom alice sends it to.
type conformanceMessage struct{ name, recipient, text string }

// conformanceMessages are the messages the fixture wraps, named as the kit names its cases: one to another person,
// a copy for the sender, a long one in characters of several bytes, and one whose seal takes NIP-44's six-byte
// length.
func conformanceMessages() []conformanceMessage {
	return []conformanceMessage{
		{"direct message", "bob", "Hello, Bob"},
		{"copy for the sender", "alice", "Hello, Bob"},
		{"long message", "bob", strings.Repeat("\U0001F469\u200d\U0001F469\u200d\U0001F467\u200d\U0001F466 ", 700)},
		{"seal longer than the two-byte length carries", "bob", strings.Repeat("words of a long message, ", 2400)},
	}
}

// makeConformanceGiftWraps is this module's fixture: alice's and bob's keys, and each message alice wraps, with
// randomness that is the same on every run.
func makeConformanceGiftWraps(t *testing.T) conformanceGiftWraps {
	t.Helper()
	fixture := conformanceGiftWraps{Implementation: "relay-go", Keys: map[string]conformanceKey{}, Now: testNow.Unix(),
		DateSpread: twoDays}
	for _, name := range []string{"alice", "bob"} {
		publicKey := sealtest.NewHolder(name).PublicKey()
		npub, err := seal.EncodeNPub(publicKey)
		if err != nil {
			t.Fatalf("%s: EncodeNPub: %v", name, err)
		}
		fixture.Keys[name] = conformanceKey{PublicKey: publicKey, NPub: npub}
	}
	alice := wrap.NewMailbox(sealtest.NewHolder("alice"), testkit.Random("gift-wrap conformance"), fixedNow,
		wrap.Options{MaxSealed: conformanceSealing})
	for _, sample := range conformanceMessages() {
		to := fixture.Keys[sample.recipient].PublicKey
		wrapped, err := alice.Wrap(t.Context(), message(to, sample.text), to)
		if err != nil {
			t.Fatalf("%s: Wrap: %v", sample.name, err)
		}
		wrapJSON, _ := wrapped.MarshalJSON()
		fixture.Wraps = append(fixture.Wraps, conformanceWrap{
			Name: sample.name, Sender: "alice", Recipient: sample.recipient, Wrap: string(wrapJSON),
			Rumor: string(sent(alice.PublicKey(), to, sample.text).MarshalRumor()),
		})
	}
	return fixture
}

// verifyConformanceGiftWraps checks a fixture from either side, as Tools/nostr-conformance checks one with
// nostr-tools: each key is its seed's; each wrap opens, under the default limits, for its recipient alone, to its
// rumor, from its sender, and names its recipient first; the seals and wraps are dated within the spread; and the
// wraps reach another person, the sender, and a seal of the six-byte length. It returns every way the fixture is
// wrong, joined, naming entries but never quoting texts or keys.
func verifyConformanceGiftWraps(fixture conformanceGiftWraps) error {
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
	names := map[string]bool{}
	var toAnother, toSender, sixByteSeal bool
	for _, entry := range fixture.Wraps {
		if names[entry.Name] {
			problems = append(problems, fmt.Errorf("two wraps called %q", entry.Name))
		}
		names[entry.Name] = true
		sealLength, err := verifyConformanceWrap(fixture, entry, publicKey)
		problems = append(problems, err)
		toAnother = toAnother || entry.Sender != entry.Recipient
		toSender = toSender || entry.Sender == entry.Recipient
		sixByteSeal = sixByteSeal || sealLength > longestTwoByteLength
	}
	if !toAnother {
		problems = append(problems, errors.New("no wrap to another person"))
	}
	if !toSender {
		problems = append(problems, errors.New("no wrap to its sender"))
	}
	if !sixByteSeal {
		problems = append(problems, errors.New("no seal of the six-byte length"))
	}
	return errors.Join(problems...)
}

// verifyConformanceKey checks that a person's key is the one their seed works out, in each form the fixture gives.
func verifyConformanceKey(name string, key conformanceKey) error {
	if key.PublicKey != sealtest.NewHolder(name).PublicKey() {
		return fmt.Errorf("%s: the public key isn't the seed's", name)
	}
	if read, err := seal.DecodeNPub(key.NPub); err != nil || read != key.PublicKey {
		return fmt.Errorf("%s: the npub isn't the public key's (%v)", name, err)
	}
	if key.SecretKey != "" && key.SecretKey != hex.EncodeToString(nostrtest.SecretKey(name)) {
		return fmt.Errorf("%s: the secret key isn't the seed's", name)
	}
	if key.NSec != "" {
		holder, err := seal.NewLocalHolder([]byte(key.NSec), bytes.NewReader(nil))
		if err != nil || holder.PublicKey() != key.PublicKey {
			return fmt.Errorf("%s: the nsec isn't the seed's key (%v)", name, err)
		}
	}
	return nil
}

// verifyConformanceWrap checks one wrap, and returns the length of its seal's JSON.
func verifyConformanceWrap(fixture conformanceGiftWraps, entry conformanceWrap,
	publicKey func(string) (string, error)) (int, error) {
	sender, err := publicKey(entry.Sender)
	if err != nil {
		return 0, fmt.Errorf("%s: %w", entry.Name, err)
	}
	recipient, err := publicKey(entry.Recipient)
	if err != nil {
		return 0, fmt.Errorf("%s: %w", entry.Name, err)
	}
	wrapped, err := nostr.ParseEvent([]byte(entry.Wrap))
	if err != nil {
		return 0, fmt.Errorf("%s: the wrap isn't an event: %w", entry.Name, err)
	}
	rumor, err := nostr.ParseRumor([]byte(entry.Rumor))
	if err != nil {
		return 0, fmt.Errorf("%s: the rumor isn't one: %w", entry.Name, err)
	}
	switch {
	case rumor.PubKey != sender:
		return 0, fmt.Errorf("%s: the rumor isn't its sender's", entry.Name)
	case len(wrapped.Tags) == 0 || !slices.Equal(wrapped.Tags[0], []string{"p", recipient}):
		return 0, fmt.Errorf("%s: the wrap doesn't name its recipient first", entry.Name)
	case wrapped.PubKey == sender:
		return 0, fmt.Errorf("%s: the wrap is signed by its sender", entry.Name)
	}
	at := func() time.Time { return time.Unix(fixture.Now, 0) }
	opening := wrap.NewMailbox(sealtest.NewHolder(entry.Recipient), bytes.NewReader(nil), at, wrap.Options{})
	opened, err := opening.Unwrap(context.Background(), wrapped)
	if err != nil {
		return 0, fmt.Errorf("%s: Unwrap: %w", entry.Name, err)
	}
	if !reflect.DeepEqual(opened.Rumor, rumor) {
		return 0, fmt.Errorf("%s: opened to another rumor", entry.Name)
	}
	for layer, date := range map[string]int64{"wrap": wrapped.CreatedAt, "seal": opened.Seal.CreatedAt} {
		if date > fixture.Now || date < fixture.Now-fixture.DateSpread {
			return 0, fmt.Errorf("%s: the %s is dated outside the spread", entry.Name, layer)
		}
	}
	sealJSON, _ := opened.Seal.MarshalJSON()
	return len(sealJSON), nil
}

// encodeConformanceGiftWraps is a fixture as the file holds it.
func encodeConformanceGiftWraps(t *testing.T, fixture conformanceGiftWraps) []byte {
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

// decodeConformanceGiftWraps reads a fixture's file strictly: a key this type doesn't have, or one given twice, is
// refused.
func decodeConformanceGiftWraps(t *testing.T, data []byte) conformanceGiftWraps {
	t.Helper()
	var read conformanceGiftWraps
	if err := strict.Decode(data, &read); err != nil {
		t.Fatalf("the file: %v", err)
	}
	return read
}

func TestConformanceGiftWrapsRoundTrip(t *testing.T) {
	made := makeConformanceGiftWraps(t)
	read := decodeConformanceGiftWraps(t, encodeConformanceGiftWraps(t, made))
	if !reflect.DeepEqual(read, made) {
		t.Error("the fixture reads back as another")
	}
	if err := verifyConformanceGiftWraps(read); err != nil {
		t.Error(err)
	}
	if again := makeConformanceGiftWraps(t); !reflect.DeepEqual(again, made) {
		t.Error("the fixture is another each time it's made")
	}
}

// The check passes the fixture as made, and with keys as the kit writes them, but refuses a fixture changed in any
// part it checks, so a fixture it passes is right in every one.
func TestConformanceGiftWrapsCheckRefusesChanges(t *testing.T) {
	bob := sealtest.NewHolder("bob").PublicKey()
	withKey := func(change func(*conformanceKey)) func(*conformanceGiftWraps) {
		return func(fixture *conformanceGiftWraps) {
			key := fixture.Keys["alice"]
			change(&key)
			fixture.Keys["alice"] = key
		}
	}
	withoutWrap := func(name string) func(*conformanceGiftWraps) {
		return func(fixture *conformanceGiftWraps) {
			fixture.Wraps = slices.DeleteFunc(fixture.Wraps, func(entry conformanceWrap) bool {
				return entry.Name == name
			})
		}
	}
	tests := []struct {
		name   string
		change func(*conformanceGiftWraps)
		passes bool
	}{
		{"as made", func(*conformanceGiftWraps) {}, true},
		{"with secret keys, as the kit writes them", func(fixture *conformanceGiftWraps) {
			for name, key := range fixture.Keys {
				key.SecretKey = hex.EncodeToString(nostrtest.SecretKey(name))
				fixture.Keys[name] = key
			}
		}, true},
		{"another public key", withKey(func(key *conformanceKey) { key.PublicKey = bob }), false},
		{"another key's npub", withKey(func(key *conformanceKey) { key.NPub, _ = seal.EncodeNPub(bob) }), false},
		{"another secret key", withKey(func(key *conformanceKey) {
			key.SecretKey = hex.EncodeToString(nostrtest.SecretKey("bob"))
		}), false},
		{"a wrap given to another recipient", func(fixture *conformanceGiftWraps) {
			fixture.Wraps[0].Recipient = "alice"
		}, false},
		{"a wrap given to another sender", func(fixture *conformanceGiftWraps) { fixture.Wraps[0].Sender = "bob" }, false},
		{"another rumor", func(fixture *conformanceGiftWraps) { fixture.Wraps[0].Rumor = fixture.Wraps[2].Rumor }, false},
		{"a wrap someone changed", func(fixture *conformanceGiftWraps) {
			fixture.Wraps[0].Wrap = strings.Replace(fixture.Wraps[0].Wrap, `"content":"`, `"content":"A`, 1)
		}, false},
		{"dates outside the spread", func(fixture *conformanceGiftWraps) { fixture.DateSpread = 0 }, false},
		{"a sender with no key", func(fixture *conformanceGiftWraps) { fixture.Wraps[1].Sender = "carol" }, false},
		{"two wraps of one name", func(fixture *conformanceGiftWraps) {
			fixture.Wraps[1].Name = fixture.Wraps[0].Name
		}, false},
		{"no copy for the sender", withoutWrap("copy for the sender"), false},
		{"no seal of the six-byte length", withoutWrap("seal longer than the two-byte length carries"), false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			fixture := makeConformanceGiftWraps(t)
			test.change(&fixture)
			err := verifyConformanceGiftWraps(fixture)
			if test.passes && err != nil {
				t.Errorf("refused: %v", err)
			}
			if !test.passes && err == nil {
				t.Error("passed")
			}
		})
	}
}

// sortedKeys is the JSON object raw with its keys sorted and no space, as the kit writes an event's JSON.
func sortedKeys(t *testing.T, raw []byte) []byte {
	t.Helper()
	decoder := json.NewDecoder(bytes.NewReader(raw))
	decoder.UseNumber()
	var object map[string]any
	if err := decoder.Decode(&object); err != nil {
		t.Fatal(err)
	}
	var written bytes.Buffer
	encoder := json.NewEncoder(&written)
	encoder.SetEscapeHTML(false)
	if err := encoder.Encode(object); err != nil {
		t.Fatal(err)
	}
	return bytes.TrimSuffix(written.Bytes(), []byte("\n"))
}

// A wrap the kit makes writes each event's keys sorted, and may carry tags of its own after its p tag, such as an
// expiration (NIP-40): Unwrap opens it as it opens its own.
func TestUnwrapOpensAWrapAsTheKitWritesIt(t *testing.T) {
	alice := sealtest.NewHolder("alice")
	bob := sealtest.NewHolder("bob").PublicKey()
	rumor := sent(alice.PublicKey(), bob, "Eight is fine")
	sealJSON := sortedKeys(t, sealOf(t, alice, bob, sortedKeys(t, rumor.MarshalRumor()), unchanged))
	oneTime := sealtest.NewHolder("one time")
	expiring, err := oneTime.Sign(t.Context(), nostr.Event{CreatedAt: testNow.Unix(), Kind: 1059,
		Tags:    [][]string{{"p", bob}, {"expiration", "1766658800"}},
		Content: encrypted(t, oneTime, bob, sealJSON)})
	if err != nil {
		t.Fatal(err)
	}
	opened, err := newMailbox("bob", testkit.Random("opening")).Unwrap(t.Context(), expiring)
	if err != nil {
		t.Fatal(err)
	}
	if !reflect.DeepEqual(opened.Rumor, rumor) || opened.Seal.PubKey != alice.PublicKey() {
		t.Errorf("opened %#v from %s", opened.Rumor, opened.Seal.PubKey)
	}
}

func TestWriteConformanceGiftWraps(t *testing.T) {
	folder := os.Getenv(conformanceDirectoryVariable)
	if os.Getenv(conformanceWriteVariable) != "1" || folder == "" {
		t.Skipf("set %s=1 and %s to write relay-go/gift-wraps.json", conformanceWriteVariable,
			conformanceDirectoryVariable)
	}
	file := filepath.Join(folder, "relay-go", "gift-wraps.json")
	if err := os.MkdirAll(filepath.Dir(file), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(file, encodeConformanceGiftWraps(t, makeConformanceGiftWraps(t)), 0o644); err != nil {
		t.Fatal(err)
	}
	data, err := os.ReadFile(file)
	if err != nil {
		t.Fatal(err)
	}
	if err := verifyConformanceGiftWraps(decodeConformanceGiftWraps(t, data)); err != nil {
		t.Error(err)
	}
}

func TestConformanceOpensTheKitsGiftWraps(t *testing.T) {
	folder := os.Getenv(conformanceDirectoryVariable)
	if folder == "" {
		t.Skipf("set %s to open namuskit-nostr/gift-wraps.json", conformanceDirectoryVariable)
	}
	data, err := os.ReadFile(filepath.Join(folder, "namuskit-nostr", "gift-wraps.json"))
	if errors.Is(err, fs.ErrNotExist) {
		t.Skip("the kit hasn't written namuskit-nostr/gift-wraps.json")
	}
	if err != nil {
		t.Fatal(err)
	}
	fixture := decodeConformanceGiftWraps(t, data)
	if fixture.Implementation != "NamusKitNostr" {
		t.Errorf("written by %q; want the kit's", fixture.Implementation)
	}
	if err := verifyConformanceGiftWraps(fixture); err != nil {
		t.Error(err)
	}
}
