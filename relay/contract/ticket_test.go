package contract_test

import (
	"encoding/json"
	"errors"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// The IDs, keys and hashes the draft tests use, made up for them.
var (
	eventID = "e1" + strings.Repeat("0", 62)
	author  = "a7" + strings.Repeat("0", 62)
	photo   = "9f" + strings.Repeat("0", 62)
	listing = "30402:" + author + ":bike-42"
)

// flagged is a draft the write policy makes when a content rule flags an event, and its JSON, written out by hand.
var flagged = contract.TicketDraft{
	Subject:  contract.Ref{Type: contract.RefEvent, Value: eventID},
	ReasonID: "content.phone",
	Field:    "content",
	Class:    "contact-info",
	Source:   "policy",
	At:       time.Date(2026, 12, 24, 10, 30, 0, 0, time.UTC),
	Refs: []contract.Ref{
		{Type: contract.RefAddress, Value: listing},
		{Type: contract.RefKey, Value: author},
		{Type: contract.RefBlob, Value: photo},
	},
}

const flaggedJSON = `{"v":1,"subject":{"type":"event","value":"` + "e1" + zeros62 + `"},"reasonID":"content.phone",` +
	`"field":"content","class":"contact-info","source":"policy","at":"2026-12-24T10:30:00Z","refs":[` +
	`{"type":"address","value":"30402:a7` + zeros62 + `:bike-42"},{"type":"key","value":"a7` + zeros62 + `"},` +
	`{"type":"blob","value":"9f` + zeros62 + `"}]}`

const zeros62 = "00000000000000000000000000000000000000000000000000000000000000"

func TestTicketDraftsRoundTrip(t *testing.T) {
	india := time.FixedZone("IST", 5*3600+1800)
	blobDraft := contract.TicketDraft{
		Subject:  contract.Ref{Type: contract.RefBlob, Value: photo},
		ReasonID: "nudity",
		Class:    "intimate-images",
		Source:   "blob.safety",
		At:       time.Date(2026, 12, 24, 16, 0, 0, 0, india),
	}
	tests := []struct {
		name  string
		draft contract.TicketDraft
		want  string
	}{
		{"a flagged event, with every value", flagged, flaggedJSON},
		{"a flagged blob, with no field or refs, at a time in another zone", blobDraft,
			`{"v":1,"subject":{"type":"blob","value":"9f` + zeros62 + `"},"reasonID":"nudity",` +
				`"class":"intimate-images","source":"blob.safety","at":"2026-12-24T10:30:00Z"}`},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			written, err := json.Marshal(test.draft)
			if err != nil {
				t.Fatal(err)
			}
			if string(written) != test.want {
				t.Errorf("wrote\n%s\nwant\n%s", written, test.want)
			}
			testkit.CheckSeeds(t, "FuzzParseTicketDraft", written)
			read, err := contract.ParseTicketDraft(written)
			if err != nil {
				t.Fatal(err)
			}
			if !read.At.Equal(test.draft.At) || read.At.Location() != time.UTC {
				t.Errorf("read at %v, want %v in UTC", read.At, test.draft.At)
			}
			read.At, test.draft.At = time.Time{}, time.Time{}
			if !reflect.DeepEqual(read, test.draft) {
				t.Errorf("read %+v\nwant %+v", read, test.draft)
			}
			var decoded contract.TicketDraft
			if err := json.Unmarshal(written, &decoded); err != nil || !decoded.At.Equal(time.Date(2026, 12, 24, 10,
				30, 0, 0, time.UTC)) {
				t.Errorf("json.Unmarshal: %+v, %v", decoded, err)
			}
		})
	}
}

func TestTicketDraftsAreReadStrictly(t *testing.T) {
	with := func(old, replacement string) string {
		changed := strings.Replace(flaggedJSON, old, replacement, 1)
		if changed == flaggedJSON {
			t.Fatalf("%q isn't in the draft", old)
		}
		return changed
	}
	tests := []struct {
		name string
		raw  string
		want strict.Errors
	}{
		{"an unknown key", with(`"source"`, `"matched":"call me","source"`),
			strict.Errors{{Path: "$.matched", Problem: strict.UnknownKey}}},
		{"an unknown key in the subject", with(`"type":"event"`, `"type":"event","text":"x"`),
			strict.Errors{{Path: "$.subject.text", Problem: strict.UnknownKey}}},
		{"a key in another case", with(`"reasonID"`, `"reasonId"`),
			strict.Errors{{Path: "$.reasonId", Problem: strict.KeyInAnotherCase}}},
		{"a key given twice", with(`"class":"contact-info"`, `"class":"contact-info","class":"other"`),
			strict.Errors{{Path: "$.class", Problem: strict.DuplicateKey}}},
		{"no version", with(`"v":1,`, ``), strict.Errors{{Path: "$", Problem: strict.MissingVersion}}},
		{"a later version", with(`"v":1`, `"v":2`), strict.Errors{{Path: "$.v", Problem: contract.UnsupportedVersion}}},
		{"an unknown type of reference", with(`"type":"key"`, `"type":"device"`),
			strict.Errors{{Path: "$.refs[1].type", Problem: contract.UnknownRefType}}},
		{"an event ID in capitals", with(`"value":"e1`, `"value":"E1`),
			strict.Errors{{Path: "$.subject.value", Problem: nostr.NotLowercaseHex}}},
		{"a reference that isn't an address", with(`"value":"30402:`, `"value":"1:`),
			strict.Errors{{Path: "$.refs[0].value", Problem: nostr.NotAddressable}}},
		{"no reason", with(`"reasonID":"content.phone",`, ``),
			strict.Errors{{Path: "$.reasonID", Problem: nostr.NoValue}}},
		{"a reason that isn't a rule's name", with(`"content.phone"`, `"content phone"`),
			strict.Errors{{Path: "$.reasonID", Problem: contract.BadName}}},
		{"a class in capitals", with(`"contact-info"`, `"Contact-Info"`),
			strict.Errors{{Path: "$.class", Problem: contract.BadName}}},
		{"a field that isn't a field's name", with(`"field":"content"`, `"field":"con.tent"`),
			strict.Errors{{Path: "$.field", Problem: contract.BadField}}},
		{"no source or time", with(`"source":"policy","at":"2026-12-24T10:30:00Z",`, ``),
			strict.Errors{{Path: "$.source", Problem: nostr.NoValue}, {Path: "$.at", Problem: nostr.NoValue}}},
		{"a time that isn't RFC 3339", with(`"2026-12-24T10:30:00Z"`, `"24 Dec 2026"`),
			strict.Errors{{Path: "$.at", Problem: strict.ValueRefused}}},
		{"no subject", with(`"subject":{"type":"event","value":"e1`+zeros62+`"},`, ``),
			strict.Errors{{Path: "$.subject", Problem: nostr.NoValue}}},
		{"a draft longer than a draft may be", with(`:bike-42"`, `:`+strings.Repeat("x", contract.MaxDraftBytes)+`"`),
			strict.Errors{{Path: "$", Problem: contract.TooLong}}},
		{"a draft that MarshalJSON writes longer than a draft may be", with(`:bike-42"`,
			`:`+strings.Repeat("<", contract.MaxDraftBytes/6+1)+`"`), strict.Errors{{Path: "$", Problem: contract.TooLong}}},
		{"a time before year 0 in UTC", with(`"2026-12-24T10:30:00Z"`, `"0000-01-01T00:30:00+01:00"`),
			strict.Errors{{Path: "$.at", Problem: strict.ValueRefused}}},
		{"a time after year 9999 in UTC", with(`"2026-12-24T10:30:00Z"`, `"9999-12-31T23:30:00-01:00"`),
			strict.Errors{{Path: "$.at", Problem: strict.ValueRefused}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParseTicketDraft", []byte(test.raw))
			_, err := contract.ParseTicketDraft([]byte(test.raw))
			refusals, isErrors := errors.AsType[strict.Errors](err)
			if !isErrors || !slices.Equal(refusals, test.want) {
				t.Errorf("got %v, want %v", err, test.want)
			}
		})
	}
}

func TestOnlyAValidDraftIsWritten(t *testing.T) {
	tests := []struct {
		name   string
		change func(*contract.TicketDraft)
		want   strict.Errors
	}{
		{"no subject", func(d *contract.TicketDraft) { d.Subject = contract.Ref{} },
			strict.Errors{{Path: "$.subject", Problem: nostr.NoValue}}},
		{"a key that isn't one", func(d *contract.TicketDraft) { d.Refs[1].Value = "npub1" },
			strict.Errors{{Path: "$.refs[1].value", Problem: nostr.NotLowercaseHex}}},
		{"an unknown type of reference", func(d *contract.TicketDraft) { d.Refs[2].Type = "photo" },
			strict.Errors{{Path: "$.refs[2].type", Problem: contract.UnknownRefType}}},
		{"no time", func(d *contract.TicketDraft) { d.At = time.Time{} },
			strict.Errors{{Path: "$.at", Problem: nostr.NoValue}}},
		{"a draft too long to write", func(d *contract.TicketDraft) {
			for range contract.MaxDraftBytes / 64 {
				d.Refs = append(d.Refs, contract.Ref{Type: contract.RefKey, Value: author})
			}
		}, strict.Errors{{Path: "$", Problem: contract.TooLong}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			draft := flagged
			draft.Refs = slices.Clone(flagged.Refs)
			test.change(&draft)
			if err := draft.Validate(); !matches(err, test.want) {
				t.Errorf("validate: %v, want %v", err, test.want)
			}
			written, err := draft.MarshalJSON()
			if written != nil || !matches(err, test.want) {
				t.Errorf("wrote %d bytes: %v, want %v", len(written), err, test.want)
			}
			if _, err := json.Marshal(draft); err == nil {
				t.Error("json.Marshal wrote an invalid draft")
			}
		})
	}
	if err := flagged.Validate(); err != nil {
		t.Errorf("a valid draft: %v", err)
	}
}

// matches reports whether err is an Errors of want's refusals.
func matches(err error, want strict.Errors) bool {
	refusals, isErrors := errors.AsType[strict.Errors](err)
	return isErrors && slices.Equal(refusals, want)
}

func TestReferencesNameWhatTheirTypeSays(t *testing.T) {
	tests := []struct {
		ref  contract.Ref
		want error
	}{
		{contract.Ref{Type: contract.RefEvent, Value: eventID}, nil},
		{contract.Ref{Type: contract.RefBlob, Value: photo}, nil},
		{contract.Ref{Type: contract.RefKey, Value: author}, nil},
		{contract.Ref{Type: contract.RefAddress, Value: listing}, nil},
		{contract.Ref{Type: contract.RefAddress, Value: "10000:" + author + ":"}, nil},
		{contract.Ref{Type: contract.RefKey, Value: strings.ToUpper(author)}, nostr.NotLowercaseHex},
		{contract.Ref{Type: contract.RefEvent, Value: eventID[:63]}, nostr.NotLowercaseHex},
		{contract.Ref{Type: contract.RefBlob, Value: ""}, nostr.NotLowercaseHex},
		{contract.Ref{Type: contract.RefAddress, Value: author}, nostr.NotAnAddress},
		{contract.Ref{Type: contract.RefAddress, Value: "1:" + author + ":"}, nostr.NotAddressable},
		{contract.Ref{Type: "photo", Value: photo}, contract.UnknownRefType},
		{contract.Ref{}, contract.UnknownRefType},
	}
	for _, test := range tests {
		if err := test.ref.Validate(); !errors.Is(err, test.want) || (err == nil) != (test.want == nil) {
			t.Errorf("%+v: %v, want %v", test.ref, err, test.want)
		}
	}
}
