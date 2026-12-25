package plans_test

import (
	"encoding/json"
	"errors"
	"reflect"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// Public values the steps name: NIP-19's sample key, an event ID made with it, the SHA-256 of no bytes, an address
// of the key's, a link to the blob on a documentation host, a ticket number and a label namespace.
const (
	sampleKey     = "7e7e9c42a91bfef19fa929e5fda1b72e0ebc1a4c1141673e2794234d86addf4e"
	sampleEventID = "eeaf6019d3539958822e623fa80fea5459003a6d9bfbf79014b01fd9bb11d46b"
	sampleBlob    = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
	sampleAddress = "30402:" + sampleKey + ":bike-1"
	sampleURL     = "https://cdn.example.org/" + sampleBlob + ".jpg"
	sampleTicket  = "R-7K2M-9QXD-4HTA"
	sampleSpace   = "org.example.moderation"
)

// kindSample is one step of a kind, as a step is written.
type kindSample struct {
	kind plans.Kind
	json string
}

// stepsByKind is every kind of step, each written as a step is written, worked out by hand from the kind's fields.
func stepsByKind() []kindSample {
	return []kindSample{
		{plans.KindSeal, `{"kind":"seal","ticket":"` + sampleTicket + `","events":["` + sampleEventID + `"],` +
			`"addresses":["` + sampleAddress + `"],"keys":["` + sampleKey + `"],"blobs":["` + sampleBlob + `"]}`},
		{plans.KindSeal, `{"kind":"seal","ticket":"` + sampleTicket + `","keys":["` + sampleKey + `"],"wrapsTo":["` +
			sampleKey + `"]}`},
		{plans.KindDeny, `{"kind":"deny","bans":[{"type":"event","value":"` + sampleEventID + `"},` +
			`{"type":"address","value":"` + sampleAddress + `"},{"type":"vanished","value":"` + sampleKey + `",` +
			`"at":1764547201}]}`},
		{plans.KindUndeny, `{"kind":"undeny","bans":[{"type":"held","value":"` + sampleEventID + `"}]}`},
		{plans.KindHold, `{"kind":"hold","events":["` + sampleEventID + `"]}`},
		{plans.KindRelease, `{"kind":"release","events":["` + sampleEventID + `"]}`},
		{plans.KindImport, `{"kind":"import","events":["` + sampleEventID + `"]}`},
		{plans.KindDeleteEvents, `{"kind":"delete-events","events":["` + sampleEventID + `"],` +
			`"addresses":["` + sampleAddress + `"]}`},
		{plans.KindDeleteEvents, `{"kind":"delete-events","keys":["` + sampleKey + `"],"wrapsTo":["` + sampleKey +
			`"],"until":1764547200}`},
		{plans.KindDeleteBlobs, `{"kind":"delete-blobs","blobs":["` + sampleBlob + `"]}`},
		{plans.KindDeleteBlobs, `{"kind":"delete-blobs","keys":["` + sampleKey + `"],"until":1764547200}`},
		{plans.KindPurgeCache, `{"kind":"purge-cache","urls":["` + sampleURL + `"]}`},
		{plans.KindEvict, `{"kind":"evict","events":["` + sampleEventID + `"],"addresses":["` + sampleAddress + `"],` +
			`"keys":["` + sampleKey + `"],"blobs":["` + sampleBlob + `"]}`},
		{plans.KindForget, `{"kind":"forget","module":"policy","keys":["` + sampleKey + `"]}`},
		{plans.KindForget, `{"kind":"forget","module":"push","keys":["` + sampleKey + `"]}`},
		{plans.KindLabel, `{"kind":"label","label":"removed","namespace":"` + sampleSpace + `","events":["` +
			sampleEventID + `"],"addresses":["` + sampleAddress + `"]}`},
		{plans.KindUnlabel, `{"kind":"unlabel","label":"held","namespace":"` + sampleSpace + `","events":["` +
			sampleEventID + `"]}`},
		{plans.KindNotifyAuthor, `{"kind":"notify-author","outcome":"removed","keys":["` + sampleKey + `"]}`},
		{plans.KindNotifyReporter, `{"kind":"notify-reporter","outcome":"approved"}`},
		{plans.KindMove, `{"kind":"move","to":"decided"}`},
	}
}

func TestEveryKindRoundTripsStrictly(t *testing.T) {
	covered := map[plans.Kind]bool{}
	for _, test := range stepsByKind() {
		t.Run(string(test.kind), func(t *testing.T) {
			step, err := plans.ParseStep([]byte(test.json))
			if err != nil {
				t.Fatalf("ParseStep: %v", err)
			}
			if step.Kind != test.kind {
				t.Errorf("Kind = %q, want %q", step.Kind, test.kind)
			}
			written, err := json.Marshal(step)
			if err != nil {
				t.Fatalf("Marshal: %v", err)
			}
			if string(written) != test.json {
				t.Errorf("Marshal:\n got %s\nwant %s", written, test.json)
			}
			var decoded plans.Step
			if err := json.Unmarshal(written, &decoded); err != nil || !reflect.DeepEqual(decoded, step) {
				t.Errorf("Unmarshal = %+v, %v; want %+v", decoded, err, step)
			}
		})
		covered[test.kind] = true
	}
	for _, kind := range plans.Kinds() {
		if !covered[kind] {
			t.Errorf("no step of kind %q is written here", kind)
		}
	}
	if len(covered) != len(plans.Kinds()) {
		t.Errorf("%d kinds written here, Kinds gives %d", len(covered), len(plans.Kinds()))
	}
}

func TestTheStepKindSet(t *testing.T) {
	want := []plans.Kind{"seal", "deny", "undeny", "hold", "release", "import", "delete-events", "delete-blobs",
		"purge-cache", "evict", "forget", "label", "unlabel", "notify-author", "notify-reporter", "move"}
	if got := plans.Kinds(); !reflect.DeepEqual(got, want) {
		t.Errorf("Kinds() = %v, want %v", got, want)
	}
}

func TestStepRefusals(t *testing.T) {
	quote := func(values ...string) string { return `["` + strings.Join(values, `","`) + `"]` }
	tests := []struct {
		name string
		json string
		want strict.Errors
	}{
		{"no kind", `{"events":` + quote(sampleEventID) + `}`, strict.Errors{{Path: "$.kind", Problem: plans.NoValue}}},
		{"an unknown kind", `{"kind":"erase","events":` + quote(sampleEventID) + `}`,
			strict.Errors{{Path: "$.kind", Problem: plans.BadKind}}},
		{"a key no step has", `{"kind":"hold","events":` + quote(sampleEventID) + `,"extra":1}`,
			strict.Errors{{Path: "$.extra", Problem: strict.UnknownKey}}},
		{"a field its kind doesn't take", `{"kind":"hold","events":` + quote(sampleEventID) + `,"urls":` +
			quote(sampleURL) + `}`, strict.Errors{{Path: "$.urls", Problem: plans.NotTaken}}},
		{"a required field left out", `{"kind":"forget","keys":` + quote(sampleKey) + `}`,
			strict.Errors{{Path: "$.module", Problem: plans.NoValue}}},
		{"a required field as null", `{"kind":"move","to":null}`,
			strict.Errors{{Path: "$.to", Problem: plans.NoValue}}},
		{"a step that names nothing", `{"kind":"evict"}`, strict.Errors{{Path: "$", Problem: plans.NoTarget}}},
		{"an empty list", `{"kind":"hold","events":[]}`, strict.Errors{{Path: "$.events", Problem: plans.NoValue}}},
		{"an ID in capitals", `{"kind":"hold","events":` + quote(strings.ToUpper(sampleEventID)) + `}`,
			strict.Errors{{Path: "$.events[0]", Problem: plans.NotHex}}},
		{"a short key", `{"kind":"evict","keys":` + quote(sampleKey[:62]) + `}`,
			strict.Errors{{Path: "$.keys[0]", Problem: plans.NotHex}}},
		{"an address no event has", `{"kind":"evict","addresses":` + quote("1:"+sampleKey+":x") + `}`,
			strict.Errors{{Path: "$.addresses[0]", Problem: plans.BadAddress}}},
		{"a link that isn't a web address", `{"kind":"purge-cache","urls":` + quote("ftp://cdn.example.org/a") +
			`}`, strict.Errors{{Path: "$.urls[0]", Problem: plans.BadURL}}},
		{"a link with no host", `{"kind":"purge-cache","urls":` + quote("https:///a") + `}`,
			strict.Errors{{Path: "$.urls[0]", Problem: plans.BadURL}}},
		{"a link with a user", `{"kind":"purge-cache","urls":` + quote("https://name@cdn.example.org/a") + `}`,
			strict.Errors{{Path: "$.urls[0]", Problem: plans.BadURL}}},
		{"a relative link", `{"kind":"purge-cache","urls":` + quote("/a.jpg") + `}`,
			strict.Errors{{Path: "$.urls[0]", Problem: plans.BadURL}}},
		{"until with IDs", `{"kind":"delete-events","events":` + quote(sampleEventID) + `,"until":1764547200}`,
			strict.Errors{{Path: "$.until", Problem: plans.UntilWithoutKeys}}},
		{"until with no keys", `{"kind":"delete-blobs","blobs":` + quote(sampleBlob) + `,"until":1764547200}`,
			strict.Errors{{Path: "$.until", Problem: plans.UntilWithoutKeys}}},
		{"until of no time", `{"kind":"delete-events","keys":` + quote(sampleKey) + `,"until":-1}`,
			strict.Errors{{Path: "$.until", Problem: plans.BadTime}}},
		{"a ban of an unknown type", `{"kind":"deny","bans":[{"type":"word","value":"x"}]}`,
			strict.Errors{{Path: "$.bans[0].type", Problem: plans.BadBanType}}},
		{"a ban with no value", `{"kind":"deny","bans":[{"type":"event"}]}`,
			strict.Errors{{Path: "$.bans[0].value", Problem: plans.NoValue}}},
		{"a ban whose value isn't its type's", `{"kind":"deny","bans":[{"type":"event","value":"` + sampleAddress +
			`"}]}`, strict.Errors{{Path: "$.bans[0].value", Problem: plans.BadBanValue}}},
		{"a ban's time on a ban that isn't a vanishing", `{"kind":"deny","bans":[{"type":"key","value":"` +
			sampleKey + `","at":1764547200}]}`, strict.Errors{{Path: "$.bans[0].at", Problem: plans.NotTaken}}},
		{"a vanishing with no time", `{"kind":"deny","bans":[{"type":"vanished","value":"` + sampleKey + `"}]}`,
			strict.Errors{{Path: "$.bans[0].at", Problem: plans.NoValue}}},
		{"a vanishing before 1970 began", `{"kind":"deny","bans":[{"type":"vanished","value":"` + sampleKey +
			`","at":0}]}`, strict.Errors{{Path: "$.bans[0].at", Problem: plans.BadTime}}},
		{"a time on a lift", `{"kind":"undeny","bans":[{"type":"vanished","value":"` + sampleKey +
			`","at":1764547200}]}`, strict.Errors{{Path: "$.bans[0].at", Problem: plans.NotTaken}}},
		{"no bans", `{"kind":"deny","bans":[]}`, strict.Errors{{Path: "$.bans", Problem: plans.NoValue}}},
		{"a label of no namespace's shape", `{"kind":"label","label":"removed","namespace":"a b","events":` +
			quote(sampleEventID) + `}`, strict.Errors{{Path: "$.namespace", Problem: plans.BadNamespace}}},
		{"a label with no namespace", `{"kind":"unlabel","label":"held","events":` + quote(sampleEventID) + `}`,
			strict.Errors{{Path: "$.namespace", Problem: plans.NoValue}}},
		{"a label on a blob", `{"kind":"label","label":"removed","namespace":"` + sampleSpace + `","blobs":` +
			quote(sampleBlob) + `}`, strict.Errors{{Path: "$.blobs", Problem: plans.NotTaken}, {Path: "$",
			Problem: plans.NoTarget}}},
		{"a module that keeps nothing of a key's", `{"kind":"forget","module":"search","keys":` +
			quote(sampleKey) + `}`, strict.Errors{{Path: "$.module", Problem: plans.BadModule}}},
		{"an unknown outcome", `{"kind":"notify-reporter","outcome":"maybe"}`,
			strict.Errors{{Path: "$.outcome", Problem: plans.BadOutcome}}},
		{"a notice to no author", `{"kind":"notify-author","outcome":"removed"}`,
			strict.Errors{{Path: "$.keys", Problem: plans.NoValue}}},
		{"a move that closes the case", `{"kind":"move","to":"closed"}`,
			strict.Errors{{Path: "$.to", Problem: plans.BadMove}}},
		{"a move to no state", `{"kind":"move","to":"done"}`, strict.Errors{{Path: "$.to", Problem: plans.BadMove}}},
		{"a seal for no ticket", `{"kind":"seal","events":` + quote(sampleEventID) + `}`,
			strict.Errors{{Path: "$.ticket", Problem: plans.NoValue}}},
		{"a seal for a ticket as typed", `{"kind":"seal","ticket":"r7k2m9qxd4hta","events":` +
			quote(sampleEventID) + `}`, strict.Errors{{Path: "$.ticket", Problem: cases.NotATicketNumber}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParseStep", []byte(test.json))
			step, err := plans.ParseStep([]byte(test.json))
			var got strict.Errors
			if !errors.As(err, &got) {
				t.Fatalf("ParseStep = %+v, %v; want %v", step, err, test.want)
			}
			if !reflect.DeepEqual(got, test.want) {
				t.Errorf("ParseStep refused\n got %v\nwant %v", got, test.want)
			}
			if !reflect.DeepEqual(step, plans.Step{}) {
				t.Errorf("ParseStep gave %+v with its refusal", step)
			}
		})
	}
}

func TestAStepParseStepRefusesIsNotWritten(t *testing.T) {
	tests := []struct {
		name string
		step plans.Step
		want strict.Errors
	}{
		{"no kind", plans.Step{Events: []string{sampleEventID}}, strict.Errors{{Path: "$.kind", Problem: plans.NoValue}}},
		{"an empty list", plans.Step{Kind: plans.KindHold, Events: []string{}},
			strict.Errors{{Path: "$.events", Problem: plans.NoValue}}},
		{"a field its kind doesn't take", plans.Step{Kind: plans.KindMove, To: cases.Decided,
			Events: []string{sampleEventID}}, strict.Errors{{Path: "$.events", Problem: plans.NotTaken}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			data, err := json.Marshal(test.step)
			var got strict.Errors
			if !errors.As(err, &got) || !reflect.DeepEqual(got, test.want) {
				t.Errorf("Marshal = %s, %v; want %v", data, err, test.want)
			}
		})
	}
}
