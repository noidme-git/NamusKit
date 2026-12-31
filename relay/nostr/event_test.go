package nostr_test

import (
	"encoding/json"
	"errors"
	"fmt"
	"reflect"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// A signed note: NIP-19's sample key's "hello" at 1700000000, with no tags. Its ID and signature were made by
// BIP-340's reference implementation, outside this module.
const (
	samplePubKey = "7e7e9c42a91bfef19fa929e5fda1b72e0ebc1a4c1141673e2794234d86addf4e"
	sampleID     = "eeaf6019d3539958822e623fa80fea5459003a6d9bfbf79014b01fd9bb11d46b"
	sampleSig    = "40045d0127d727726c2be839764058c35f1824bc71b2dafff5fdfc9f897c1430" +
		"4f92e08d0c6be1db907483e2356f17110e786d693b70fa5fbf819460dea0b398"
)

// cleanEvent is an event every rule reads: the sample's fields, with two tags. The tags change its hash, which
// ParseEvent doesn't check.
const cleanEvent = `{"id":"` + sampleID + `","pubkey":"` + samplePubKey + `","created_at":1700000000,"kind":1,` +
	`"tags":[["p","` + samplePubKey + `"],["t","go"]],"content":"hello","sig":"` + sampleSig + `"}`

// edited is cleanEvent with its first old replaced by replacement.
func edited(old, replacement string) string {
	return strings.Replace(cleanEvent, old, replacement, 1)
}

// refusalsAt is problem at path's places from first to before last, path given with %d for the index.
func refusalsAt(problem strict.Problem, path string, first, last int) strict.Errors {
	var refusals strict.Errors
	for index := first; index < last; index++ {
		refusals = append(refusals, strict.Error{Path: fmt.Sprintf(path, index), Problem: problem})
	}
	return refusals
}

// capped is what a list whose every value breaks one rule gives, however long it is: as many refusals as an Errors
// holds, at its first places, and TooManyRefusals at the next.
func capped(problem strict.Problem, path string) strict.Errors {
	return append(refusalsAt(problem, path, 0, strict.MaximumRefusals),
		strict.Error{Path: fmt.Sprintf(path, strict.MaximumRefusals), Problem: strict.TooManyRefusals})
}

func TestParseEventReadsAnEvent(t *testing.T) {
	got, err := nostr.ParseEvent([]byte(cleanEvent))
	if err != nil {
		t.Fatalf("ParseEvent: %v", err)
	}
	want := nostr.Event{
		ID:        sampleID,
		PubKey:    samplePubKey,
		CreatedAt: 1700000000,
		Kind:      1,
		Tags:      [][]string{{"p", samplePubKey}, {"t", "go"}},
		Content:   "hello",
		Sig:       sampleSig,
	}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("ParseEvent:\n got %#v\nwant %#v", got, want)
	}
	noTags, err := nostr.ParseEvent([]byte(edited(`[["p","`+samplePubKey+`"],["t","go"]]`, `[]`)))
	if err != nil || noTags.Tags == nil || len(noTags.Tags) != 0 {
		t.Errorf("an event with no tags: %#v, %v; want empty tags, not nil", noTags.Tags, err)
	}
}

func TestParseEventIsStrict(t *testing.T) {
	tests := []struct {
		name string
		raw  string
		want strict.Errors // nil: the event is read
	}{
		{"a key in another case", edited(`"kind":1`, `"Kind":1`),
			strict.Errors{{Path: "$.Kind", Problem: strict.KeyInAnotherCase}}},
		{"a Kelvin-sign K, which folds to k", edited(`"kind":1`, "\"\u212Aind\":1"),
			strict.Errors{{Path: `$["\u212aind"]`, Problem: strict.KeyInAnotherCase}}},
		{"a key given twice", edited(`"content":"hello"`, `"content":"hello","content":"bye"`),
			strict.Errors{{Path: "$.content", Problem: strict.DuplicateKey}}},
		{"a key given twice deeper down", edited(`"content"`, `"extra":{"a":1,"a":2},"content"`),
			strict.Errors{{Path: "$.extra", Problem: strict.UnknownKey}, {Path: "$.extra.a", Problem: strict.DuplicateKey}}},
		{"a key no event has", edited(`"content"`, `"extra":true,"content"`),
			strict.Errors{{Path: "$.extra", Problem: strict.UnknownKey}}},
		{"a date with a fraction", edited(`1700000000`, `1700000000.5`),
			strict.Errors{{Path: "$.created_at", Problem: strict.BadNumber}}},
		{"a kind with an exponent", edited(`"kind":1`, `"kind":1e0`),
			strict.Errors{{Path: "$.kind", Problem: strict.BadNumber}}},
		{"a kind as a string", edited(`"kind":1`, `"kind":"1"`),
			strict.Errors{{Path: "$.kind", Problem: strict.WrongType}}},
		{"the largest kind", edited(`"kind":1`, `"kind":65535`), nil},
		{"a kind above 65,535", edited(`"kind":1`, `"kind":65536`),
			strict.Errors{{Path: "$.kind", Problem: nostr.OutOfRange}}},
		{"a kind below 0", edited(`"kind":1`, `"kind":-1`),
			strict.Errors{{Path: "$.kind", Problem: nostr.OutOfRange}}},
		{"a date before 1970", edited(`1700000000`, `-1`),
			strict.Errors{{Path: "$.created_at", Problem: nostr.OutOfRange}}},
		{"the largest date every reader holds exactly", edited(`1700000000`, `9007199254740991`), nil},
		{"a date past it", edited(`1700000000`, `9007199254740992`),
			strict.Errors{{Path: "$.created_at", Problem: nostr.OutOfRange}}},
		{"an ID in uppercase hex", edited(sampleID, strings.ToUpper(sampleID)),
			strict.Errors{{Path: "$.id", Problem: nostr.NotLowercaseHex}}},
		{"an ID that isn't hex", edited(sampleID, "zz"+sampleID[2:]),
			strict.Errors{{Path: "$.id", Problem: nostr.NotLowercaseHex}}},
		{"a public key two digits short", edited(samplePubKey+`","created_at`, samplePubKey[2:]+`","created_at`),
			strict.Errors{{Path: "$.pubkey", Problem: nostr.NotLowercaseHex}}},
		{"a signature of 64 digits", edited(sampleSig, sampleSig[:64]),
			strict.Errors{{Path: "$.sig", Problem: nostr.NotLowercaseHex}}},
		{"a number in a tag", edited(`["t","go"]`, `["t",1]`),
			strict.Errors{{Path: "$.tags[1][1]", Problem: strict.WrongType}}},
		{"null in a tag", edited(`["t","go"]`, `["t",null]`),
			strict.Errors{{Path: "$.tags[1][1]", Problem: strict.WrongType}}},
		{"a tag with no name", edited(`["t","go"]`, `[]`),
			strict.Errors{{Path: "$.tags[1]", Problem: nostr.UnnamedTag}}},
		{"a null tag", edited(`["t","go"]`, `null`),
			strict.Errors{{Path: "$.tags[1]", Problem: nostr.UnnamedTag}}},
		{"10,000 tags with no name: as many refusals as strict gives",
			edited(`[["p","`+samplePubKey+`"],["t","go"]]`, "["+strings.Repeat("[],", 9_999)+"[]]"),
			capped(nostr.UnnamedTag, "$.tags[%d]")},
		{"tags as an object", edited(`[["p","`+samplePubKey+`"],["t","go"]]`, `{}`),
			strict.Errors{{Path: "$.tags", Problem: strict.WrongType}}},
		{"no signature", edited(`,"sig":"`+sampleSig+`"`, ``),
			strict.Errors{{Path: "$.sig", Problem: nostr.NoValue}}},
		{"null content", edited(`"hello"`, `null`),
			strict.Errors{{Path: "$.content", Problem: nostr.NoValue}}},
		{"every problem of the values at once",
			strings.Replace(edited(sampleID, strings.ToUpper(sampleID)), `"kind":1`, `"kind":70000`, 1),
			strict.Errors{{Path: "$.id", Problem: nostr.NotLowercaseHex}, {Path: "$.kind", Problem: nostr.OutOfRange}}},
		{"data after the event", cleanEvent + ` {}`,
			strict.Errors{{Path: "$", Problem: strict.TrailingData}}},
		{"not an object", `[]`,
			strict.Errors{{Path: "$", Problem: strict.WrongType}}},
		{"a value nested past strict's deepest", edited(`"content"`,
			`"extra":`+strings.Repeat("[", 200)+strings.Repeat("]", 200)+`,"content"`),
			strict.Errors{{Path: "$.extra", Problem: strict.UnknownKey},
				{Path: "$.extra" + strings.Repeat("[0]", 127), Problem: strict.TooDeep}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParseEvent", []byte(test.raw))
			_, err := nostr.ParseEvent([]byte(test.raw))
			if test.want == nil {
				if err != nil {
					t.Fatalf("refused: %v", err)
				}
				return
			}
			var got strict.Errors
			if !errors.As(err, &got) {
				t.Fatalf("got %v (%T), want %v", err, err, test.want)
			}
			if !slices.Equal(got, test.want) {
				t.Errorf("got  %v\nwant %v", got, test.want)
			}
		})
	}
}

// An event in a message, a line or a file decodes itself through ParseEvent, whichever decoder reads it: strict, which
// puts ParseEvent's refusals under the event's path, or encoding/json. So no reader takes an event ParseEvent refuses.
func TestAnEventDecodesItselfStrictly(t *testing.T) {
	type message struct {
		Event nostr.Event `json:"event"`
	}
	var inMessage message
	err := strict.Decode([]byte(`{"event":`+edited(`"kind":1`, `"kind":70000`)+`}`), &inMessage)
	want := strict.Errors{{Path: "$.event.kind", Problem: nostr.OutOfRange}}
	var refusals strict.Errors
	if !errors.As(err, &refusals) || !slices.Equal(refusals, want) {
		t.Errorf("strict.Decode: got %v, want %v", err, want)
	}
	refused := []struct{ name, raw string }{
		{"a kind above 65,535", edited(`"kind":1`, `"kind":70000`)},
		{"an ID in uppercase hex", edited(sampleID, strings.ToUpper(sampleID))},
		{"null tags", edited(`[["p","`+samplePubKey+`"],["t","go"]]`, `null`)},
		{"no signature", edited(`,"sig":"`+sampleSig+`"`, ``)},
		{"a key in another case", edited(`"kind":1`, `"Kind":1`)},
		{"null", `null`},
	}
	for _, test := range refused {
		testkit.CheckSeeds(t, "FuzzParseEvent", []byte(test.raw))
		var event nostr.Event
		if err := json.Unmarshal([]byte(test.raw), &event); !errors.As(err, new(strict.Errors)) {
			t.Errorf("json.Unmarshal of %s: got %v, want ParseEvent's refusal", test.name, err)
		}
	}
	var read nostr.Event
	if err := json.Unmarshal([]byte(cleanEvent), &read); err != nil {
		t.Fatalf("json.Unmarshal: %v", err)
	}
	if parsed, _ := nostr.ParseEvent([]byte(cleanEvent)); !reflect.DeepEqual(read, parsed) {
		t.Errorf("json.Unmarshal: got %+v, want ParseEvent's %+v", read, parsed)
	}
	if err := strict.Decode([]byte(`{"event":`+cleanEvent+`}`), &inMessage); err != nil ||
		!reflect.DeepEqual(inMessage.Event, read) {
		t.Errorf("strict.Decode: got %+v, %v", inMessage.Event, err)
	}
}

// IsEventID and IsPublicKey take the form alone, as NIP-01 writes an event's id and its pubkey: 64 lowercase hex
// digits.
func TestIsEventIDAndIsPublicKey(t *testing.T) {
	tests := []struct {
		name string
		text string
		want bool
	}{
		{"an event's ID", sampleID, true},
		{"the least", strings.Repeat("0", 64), true},
		{"the greatest", strings.Repeat("f", 64), true},
		{"in upper case", strings.ToUpper(sampleID), false},
		{"one upper-case digit", "E" + sampleID[1:], false},
		{"a digit short", sampleID[:63], false},
		{"a digit over", sampleID + "0", false},
		{"a signature's length", sampleSig, false},
		{"a digit past f", "g" + sampleID[1:], false},
		{"a space", " " + sampleID[1:], false},
		{"empty", "", false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			for name, is := range map[string]func(string) bool{"IsEventID": nostr.IsEventID,
				"IsPublicKey": nostr.IsPublicKey} {
				if got := is(test.text); got != test.want {
					t.Errorf("%s(%q) = %v, want %v", name, test.text, got, test.want)
				}
			}
		})
	}
}
