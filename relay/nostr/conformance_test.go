package nostr_test

import (
	"bytes"
	"context"
	"encoding/json"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// The conformance fixture this module writes for the Swift kits to verify, beside the ones Tools/nostr-conformance
// trades with another implementation. With RELAY_CONFORMANCE_WRITE=1 and NOSTR_CONFORMANCE_DIR set,
// TestWriteConformanceEvents writes relay-go/events.json in that folder; otherwise it skips, and
// TestConformanceEventsRoundTrip still builds the fixture and reads it back, writing nothing.
//
// Each event's JSON is the exact text this module writes, kept as a string, so the kit reads the bytes that would go
// over the wire. The file's shape is its own, conformanceEvents: it isn't the events.json Tools/nostr-conformance
// trades, whose entries also give each event's ID as a NIP-19 note, and which also lists rumors. A reader decodes it
// with a type of its own. The keys come from nostrtest's seeds, which the kit's test support works out the same way: they're
// public, and protect nothing.

// The environment variables that turn the writing on and name the folder.
const (
	conformanceWriteVariable     = "RELAY_CONFORMANCE_WRITE"
	conformanceDirectoryVariable = "NOSTR_CONFORMANCE_DIR"
)

// conformanceEvents is relay-go/events.json: signed events of every kind class, with tags of every shape, both ends
// of the date range, and text that needs every escape JSON has and some it mustn't use.
type conformanceEvents struct {
	// Implementation names who wrote the file.
	Implementation string `json:"implementation"`
	// Keys are the signers' public keys, by their seeds.
	Keys map[string]conformanceKey `json:"keys"`
	// Events are the signed events.
	Events []conformanceEvent `json:"events"`
}

// conformanceKey is a signer's public key, as 64 lowercase hex digits.
type conformanceKey struct {
	PublicKey string `json:"publicKey"`
}

// conformanceEvent is one signed event: its name, its signer's seed, its JSON, and its kind's class.
type conformanceEvent struct {
	Name        string `json:"name"`
	Signer      string `json:"signer"`
	JSON        string `json:"json"`
	Replaceable bool   `json:"replaceable"`
	Ephemeral   bool   `json:"ephemeral"`
	Addressable bool   `json:"addressable"`
}

// conformanceSample is an event to sign for the fixture, and who signs it.
type conformanceSample struct {
	name, signer string
	event        nostr.Event
}

// conformanceSamples are the fixture's events, unsigned.
func conformanceSamples() []conformanceSample {
	alice := nostrtest.NewSigner("alice").PublicKey()
	bob := nostrtest.NewSigner("bob").PublicKey()
	referenced := strings.Repeat("ab", 32)
	const at = 1700000000
	escapes := "quote \" backslash \\ slash / tab \t return \r newline \n form feed \f backspace \b " +
		"unit separator \x1f delete \x7f line separator \u2028 paragraph separator \u2029 byte order mark \ufeff " +
		"less than < greater than > ampersand & clef 𝄞 nul \x00 end"
	sample := func(name, signer string, kind nostr.Kind, tags [][]string, content string) conformanceSample {
		return conformanceSample{name: name, signer: signer,
			event: nostr.Event{CreatedAt: at, Kind: kind, Tags: tags, Content: content}}
	}
	samples := []conformanceSample{
		sample("metadata", "alice", 0, nil, `{"about":"A key for tests","name":"alice"}`),
		sample("text note with tags", "alice", 1, [][]string{
			{"p", bob, "wss://relay.example.org"}, {"e", referenced, "wss://relay.example.com"}, {"t", "nostr"},
			{"subject", "Plans"},
		}, "Hello, Nostr"),
		sample("text note with every escape", "alice", 1, nil, escapes),
		sample("text in Devanagari", "bob", 1, nil, "नमस्ते, यह एक परीक्षण है"),
		sample("empty content", "alice", 1, nil, ""),
		sample("tags of every shape", "alice", 1, [][]string{{"t"}, {"e", ""}, {"x", "", "", ""}}, ""),
		sample("follow list", "alice", 3, [][]string{{"p", bob, "wss://relay.example.org", "bob"}, {"p", alice}}, ""),
		sample("deletion", "alice", 5, [][]string{{"e", referenced}}, "posted by mistake"),
		sample("expiring note", "bob", 1, [][]string{{"expiration", "1700086400"}}, "gone tomorrow"),
		sample("proof of work commitment", "bob", 1, [][]string{{"nonce", "776797", "20"}}, "not mined"),
		sample("HTTP credential", "alice", 27235, [][]string{
			{"u", "https://files.example.com/upload"}, {"method", "PUT"},
			{"payload", strings.Repeat("0", 64)},
		}, ""),
		sample("ephemeral", "alice", 20001, nil, "typing"),
		sample("addressable", "alice", 30402, [][]string{{"d", "item-1"}, {"title", "A chair"}}, "Wooden"),
		sample("largest kind", "alice", 65535, nil, "the last kind"),
	}
	earliest := sample("earliest date", "alice", 1, nil, "1970")
	earliest.event.CreatedAt = 0
	latest := sample("latest date", "alice", 1, nil, "2^53 − 1 seconds")
	latest.event.CreatedAt = 1<<53 - 1
	return append(samples, earliest, latest)
}

// signedSample is a sample, signed, and its JSON.
type signedSample struct {
	conformanceSample
	signed nostr.Event
	json   string
}

// signConformanceSamples signs every sample and writes its JSON as this module writes an event.
func signConformanceSamples(t *testing.T) []signedSample {
	t.Helper()
	var signed []signedSample
	for _, sample := range conformanceSamples() {
		event, err := nostrtest.NewSigner(sample.signer).Sign(context.Background(), sample.event)
		if err != nil {
			t.Fatalf("%s: Sign: %v", sample.name, err)
		}
		var written bytes.Buffer
		encoder := json.NewEncoder(&written)
		encoder.SetEscapeHTML(false)
		if err := encoder.Encode(event); err != nil {
			t.Fatalf("%s: Encode: %v", sample.name, err)
		}
		signed = append(signed, signedSample{sample, event, strings.TrimSuffix(written.String(), "\n")})
	}
	return signed
}

// conformanceFixture is the file's contents for the signed samples.
func conformanceFixture(samples []signedSample) conformanceEvents {
	fixture := conformanceEvents{Implementation: "relay-go", Keys: map[string]conformanceKey{}}
	for _, sample := range samples {
		fixture.Keys[sample.signer] = conformanceKey{PublicKey: sample.signed.PubKey}
		class := sample.signed.Kind.Class()
		fixture.Events = append(fixture.Events, conformanceEvent{
			Name: sample.name, Signer: sample.signer, JSON: sample.json,
			Replaceable: class == nostr.Replaceable, Ephemeral: class == nostr.Ephemeral,
			Addressable: class == nostr.Addressable,
		})
	}
	return fixture
}

// checkConformanceFixture reads every event of a fixture back through ParseEvent and Verify, and checks it's the
// sample of its name, signed by its signer, with its kind's class.
func checkConformanceFixture(t *testing.T, fixture conformanceEvents, samples []signedSample) {
	t.Helper()
	if len(fixture.Events) != len(samples) {
		t.Fatalf("the fixture has %d events; want %d", len(fixture.Events), len(samples))
	}
	classes := map[nostr.KindClass]bool{}
	for index, entry := range fixture.Events {
		sample := samples[index]
		read, err := nostr.ParseEvent([]byte(entry.JSON))
		if err != nil {
			t.Errorf("%s: ParseEvent: %v", entry.Name, err)
			continue
		}
		if err := read.Verify(); err != nil {
			t.Errorf("%s: Verify: %v", entry.Name, err)
		}
		if entry.Name != sample.name || !reflect.DeepEqual(read, sample.signed) {
			t.Errorf("%s: read back as %+v; want %+v", entry.Name, read, sample.signed)
		}
		if fixture.Keys[entry.Signer].PublicKey != read.PubKey {
			t.Errorf("%s: signed by %s, whose key the fixture gives as %s", entry.Name, read.PubKey,
				fixture.Keys[entry.Signer].PublicKey)
		}
		class := read.Kind.Class()
		classes[class] = true
		if entry.Replaceable != (class == nostr.Replaceable) || entry.Ephemeral != (class == nostr.Ephemeral) ||
			entry.Addressable != (class == nostr.Addressable) {
			t.Errorf("%s: classes %v, %v, %v for kind %d", entry.Name, entry.Replaceable, entry.Ephemeral,
				entry.Addressable, read.Kind)
		}
	}
	if len(classes) != 4 {
		t.Errorf("the fixture has events of %d kind classes; want all 4", len(classes))
	}
}

func TestConformanceEventsRoundTrip(t *testing.T) {
	samples := signConformanceSamples(t)
	checkConformanceFixture(t, conformanceFixture(samples), samples)
}

func TestWriteConformanceEvents(t *testing.T) {
	folder := os.Getenv(conformanceDirectoryVariable)
	if os.Getenv(conformanceWriteVariable) != "1" || folder == "" {
		t.Skipf("set %s=1 and %s to write relay-go/events.json", conformanceWriteVariable,
			conformanceDirectoryVariable)
	}
	samples := signConformanceSamples(t)
	var written bytes.Buffer
	encoder := json.NewEncoder(&written)
	encoder.SetEscapeHTML(false)
	encoder.SetIndent("", "  ")
	if err := encoder.Encode(conformanceFixture(samples)); err != nil {
		t.Fatal(err)
	}
	file := filepath.Join(folder, "relay-go", "events.json")
	if err := os.MkdirAll(filepath.Dir(file), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(file, written.Bytes(), 0o644); err != nil {
		t.Fatal(err)
	}
	data, err := os.ReadFile(file)
	if err != nil {
		t.Fatal(err)
	}
	var read conformanceEvents
	if err := strict.Decode(data, &read); err != nil {
		t.Fatalf("the file written: %v", err)
	}
	checkConformanceFixture(t, read, samples)
}
