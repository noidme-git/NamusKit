package nostr_test

import (
	"encoding/json"
	"errors"
	"reflect"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// otherID is an event ID other than the sample's, and otherPubKey a key other than its author's.
const (
	otherID     = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
	otherPubKey = "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"
)

func TestParseFilterReadsAFilter(t *testing.T) {
	raw := `{"ids":["` + sampleID + `"],"authors":["` + samplePubKey + `"],"kinds":[1,30402],` +
		`"#e":["` + otherID + `"],"#p":["` + otherPubKey + `"],"#t":["go"],"#P":["` + samplePubKey + `"],` +
		`"since":10,"until":20,"limit":5,"search":"bike"}`
	got, err := nostr.ParseFilter([]byte(raw))
	if err != nil {
		t.Fatalf("ParseFilter: %v", err)
	}
	since, until, limit, search := int64(10), int64(20), int64(5), "bike"
	want := nostr.Filter{
		IDs:     []string{sampleID},
		Authors: []string{samplePubKey},
		Kinds:   []nostr.Kind{1, 30402},
		Tags:    map[string][]string{"e": {otherID}, "p": {otherPubKey}, "t": {"go"}, "P": {samplePubKey}},
		Since:   &since,
		Until:   &until,
		Limit:   &limit,
		Search:  &search,
	}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("ParseFilter:\n got %#v\nwant %#v", got, want)
	}
	empty, err := nostr.ParseFilter([]byte(`{}`))
	if err != nil || !reflect.DeepEqual(empty, nostr.Filter{}) {
		t.Errorf("an empty filter: %#v, %v", empty, err)
	}
	noKinds, err := nostr.ParseFilter([]byte(`{"kinds":[]}`))
	if err != nil || noKinds.Kinds == nil || len(noKinds.Kinds) != 0 {
		t.Errorf("an empty list of kinds: %#v, %v; want an empty list, which no event meets, not nil", noKinds.Kinds, err)
	}
}

func TestParseFilterIsStrict(t *testing.T) {
	manyCells := `"` + strings.Repeat(`u4pru",`+`"`, 999) + `u4pru"`
	tests := []struct {
		name string
		raw  string
		want strict.Errors // nil: the filter is read
	}{
		{"a key no filter has", `{"kinds":[1],"foo":1}`,
			strict.Errors{{Path: "$.foo", Problem: strict.UnknownKey}}},
		{"a key in another case", `{"KINDS":[1]}`,
			strict.Errors{{Path: "$.KINDS", Problem: strict.KeyInAnotherCase}}},
		{"a Kelvin-sign K, which folds to k", "{\"\u212Ainds\":[1]}",
			strict.Errors{{Path: `$["\u212ainds"]`, Problem: strict.KeyInAnotherCase}}},
		{"an uppercase tag letter, which is another tag", `{"#P":["` + samplePubKey + `"]}`, nil},
		{"a key given twice", `{"kinds":[1],"kinds":[2]}`,
			strict.Errors{{Path: "$.kinds", Problem: strict.DuplicateKey}}},
		{"a tag key given twice", `{"#t":["a"],"#t":["b"]}`,
			strict.Errors{{Path: `$["#t"]`, Problem: strict.DuplicateKey}}},
		{"a tag of two letters", `{"#tt":["a"]}`,
			strict.Errors{{Path: `$["#tt"]`, Problem: strict.UnknownKey}}},
		{"a tag that isn't a letter", `{"#1":["a"]}`,
			strict.Errors{{Path: `$["#1"]`, Problem: strict.UnknownKey}}},
		{"a tag with no letter", `{"#":["a"]}`,
			strict.Errors{{Path: `$["#"]`, Problem: strict.UnknownKey}}},
		{"an ID in uppercase", `{"ids":["` + strings.ToUpper(sampleID) + `"]}`,
			strict.Errors{{Path: "$.ids[0]", Problem: nostr.NotLowercaseHex}}},
		{"an ID's prefix", `{"ids":["` + sampleID[:8] + `"]}`,
			strict.Errors{{Path: "$.ids[0]", Problem: nostr.NotLowercaseHex}}},
		{"an author two digits short", `{"authors":["` + samplePubKey + `","` + samplePubKey[2:] + `"]}`,
			strict.Errors{{Path: "$.authors[1]", Problem: nostr.NotLowercaseHex}}},
		{"a #p that isn't a key", `{"#p":["bob"]}`,
			strict.Errors{{Path: `$["#p"][0]`, Problem: nostr.NotLowercaseHex}}},
		{"an #e in uppercase", `{"#e":["` + strings.ToUpper(sampleID) + `"]}`,
			strict.Errors{{Path: `$["#e"][0]`, Problem: nostr.NotLowercaseHex}}},
		{"any other tag's values as they are", `{"#d":["Bike:red"],"#E":["x"]}`, nil},
		{"a kind above 65,535", `{"kinds":[1,65536]}`,
			strict.Errors{{Path: "$.kinds[1]", Problem: nostr.OutOfRange}}},
		{"a kind with a fraction", `{"kinds":[1.5]}`,
			strict.Errors{{Path: "$.kinds[0]", Problem: strict.BadNumber}}},
		{"a since before 1970", `{"since":-1}`,
			strict.Errors{{Path: "$.since", Problem: nostr.OutOfRange}}},
		{"an until past 2^53 - 1", `{"until":9007199254740992}`,
			strict.Errors{{Path: "$.until", Problem: nostr.OutOfRange}}},
		{"a limit below 0", `{"limit":-5}`,
			strict.Errors{{Path: "$.limit", Problem: nostr.OutOfRange}}},
		{"the largest limit, on any platform", `{"limit":9007199254740991}`, nil},
		{"a limit past 2^53 - 1", `{"limit":9007199254740992}`,
			strict.Errors{{Path: "$.limit", Problem: nostr.OutOfRange}}},
		{"a limit with a fraction", `{"limit":2.5}`,
			strict.Errors{{Path: "$.limit", Problem: strict.BadNumber}}},
		{"a number in a tag's values", `{"#t":["a",1]}`,
			strict.Errors{{Path: `$["#t"][1]`, Problem: strict.WrongType}}},
		{"a search that isn't text", `{"search":1}`,
			strict.Errors{{Path: "$.search", Problem: strict.WrongType}}},
		{"every problem of the values at once", `{"ids":["x"],"kinds":[-1],"limit":-1}`,
			strict.Errors{{Path: "$.ids[0]", Problem: nostr.NotLowercaseHex}, {Path: "$.kinds[0]", Problem: nostr.OutOfRange},
				{Path: "$.limit", Problem: nostr.OutOfRange}}},
		{"not an object", `[]`,
			strict.Errors{{Path: "$", Problem: strict.WrongType}}},
		{"a thousand values: how many a relay takes is its own published limit", `{"#g":[` + manyCells + `]}`, nil},
		{"a thousand IDs that aren't hex: as many refusals as strict gives",
			`{"ids":["x"` + strings.Repeat(`,"x"`, 999) + `]}`, capped(nostr.NotLowercaseHex, "$.ids[%d]")},
		{"a thousand #p that aren't keys", `{"#p":["x"` + strings.Repeat(`,"x"`, 999) + `]}`,
			capped(nostr.NotLowercaseHex, `$["#p"][%d]`)},
		{"a thousand kinds below 0", `{"kinds":[-1` + strings.Repeat(`,-1`, 999) + `]}`,
			capped(nostr.OutOfRange, "$.kinds[%d]")},
		{"refusals of every list, counted together", `{"ids":["x"` + strings.Repeat(`,"x"`, 9) + `],"kinds":[-1` +
			strings.Repeat(`,-1`, 9) + `]}`, slices.Concat(refusalsAt(nostr.NotLowercaseHex, "$.ids[%d]", 0, 10),
			refusalsAt(nostr.OutOfRange, "$.kinds[%d]", 0, 6),
			strict.Errors{{Path: "$.kinds[6]", Problem: strict.TooManyRefusals}})},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParseFilter", []byte(test.raw))
			_, err := nostr.ParseFilter([]byte(test.raw))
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

func TestFilterMatches(t *testing.T) {
	event := nostr.Event{
		ID: sampleID, PubKey: samplePubKey, CreatedAt: 100, Kind: 1,
		Tags: [][]string{
			{"e", otherID, "wss://relay.example.com"},
			{"p", otherPubKey},
			{"t", "go"},
			{"t", "rust"},
			{"P", samplePubKey},
			{"r", "first", "second"},
			{"x"},
		},
	}
	tests := []struct {
		filter string
		want   bool
	}{
		{`{}`, true},
		{`{"ids":["` + sampleID + `"]}`, true},
		{`{"ids":["` + otherID + `"]}`, false},
		{`{"ids":[]}`, false},
		{`{"authors":["` + otherPubKey + `","` + samplePubKey + `"]}`, true},
		{`{"authors":["` + otherPubKey + `"]}`, false},
		{`{"kinds":[7,1]}`, true},
		{`{"kinds":[7]}`, false},
		{`{"kinds":[]}`, false},
		{`{"since":100}`, true},
		{`{"since":101}`, false},
		{`{"until":100}`, true},
		{`{"until":99}`, false},
		{`{"#e":["` + otherID + `"]}`, true},
		{`{"#e":["` + sampleID + `"]}`, false},
		{`{"#t":["rust"]}`, true},
		{`{"#t":["java","go"]}`, true},
		{`{"#t":["java"]}`, false},
		{`{"#t":[]}`, false},
		{`{"#r":["second"]}`, false},
		{`{"#x":[""]}`, false},
		{`{"#p":["` + otherPubKey + `"]}`, true},
		{`{"#P":["` + samplePubKey + `"]}`, true},
		{`{"#P":["` + otherPubKey + `"]}`, false},
		{`{"#q":["go"]}`, false},
		{`{"limit":0}`, true},
		{`{"search":"anything at all"}`, true},
		{`{"ids":["` + sampleID + `"],"authors":["` + samplePubKey + `"],"kinds":[1],"#t":["go"],"since":1,"until":100}`, true},
		{`{"ids":["` + sampleID + `"],"authors":["` + samplePubKey + `"],"kinds":[1],"#t":["go"],"since":1,"until":99}`, false},
	}
	for _, test := range tests {
		filter, err := nostr.ParseFilter([]byte(test.filter))
		if err != nil {
			t.Fatalf("%s: %v", test.filter, err)
		}
		if got := filter.Matches(event); got != test.want {
			t.Errorf("%s: Matches is %v, want %v", test.filter, got, test.want)
		}
	}
}

// A filter decodes itself through ParseFilter, whichever decoder reads it, so no reader drops a tag condition or takes
// a key ParseFilter refuses.
func TestAFilterDecodesItselfStrictly(t *testing.T) {
	var filter nostr.Filter
	if err := json.Unmarshal([]byte(`{"kinds":[1],"#e":["`+otherID+`"]}`), &filter); err != nil {
		t.Fatalf("json.Unmarshal: %v", err)
	}
	if !reflect.DeepEqual(filter.Tags, map[string][]string{"e": {otherID}}) {
		t.Errorf("json.Unmarshal kept the tags %v; want #e's", filter.Tags)
	}
	if filter.Matches(nostr.Event{Kind: 1}) {
		t.Errorf("an event with no e tag meets a filter that asks for one")
	}
	for _, raw := range []string{`{"foo":1}`, `{"Kinds":[1]}`, `{"kinds":[70000]}`, `{"ids":["x"]}`} {
		testkit.CheckSeeds(t, "FuzzParseFilter", []byte(raw))
		if err := json.Unmarshal([]byte(raw), &nostr.Filter{}); !errors.As(err, new(strict.Errors)) {
			t.Errorf("json.Unmarshal of %s: got %v, want ParseFilter's refusal", raw, err)
		}
	}
	var request struct {
		Filters []nostr.Filter `json:"filters"`
	}
	err := strict.Decode([]byte(`{"filters":[{"kinds":[1]},{"kinds":[1,70000]}]}`), &request)
	want := strict.Errors{{Path: "$.filters[1].kinds[1]", Problem: nostr.OutOfRange}}
	var refusals strict.Errors
	if !errors.As(err, &refusals) || !slices.Equal(refusals, want) {
		t.Errorf("strict.Decode: got %v, want %v", err, want)
	}
}

// A filter writes itself as NIP-01 gives it, as a client sends it in a REQ: the keys it sets, in one order, a list
// left nil left out and an empty one kept, as no event meets it, and a tag name with no values as an empty list.
func TestAFilterWritesItselfAsNIP01GivesIt(t *testing.T) {
	since, until, limit, search := int64(10), int64(20), int64(0), `a "quoted" <bike>`
	tests := []struct {
		name   string
		filter nostr.Filter
		want   string
	}{
		{"no condition", nostr.Filter{}, `{}`},
		{"every key", nostr.Filter{
			IDs:     []string{sampleID},
			Authors: []string{samplePubKey},
			Kinds:   []nostr.Kind{1, 30402},
			Tags:    map[string][]string{"t": {"go"}, "P": {samplePubKey}, "e": {otherID}},
			Since:   &since, Until: &until, Limit: &limit, Search: &search,
		}, `{"ids":["` + sampleID + `"],"authors":["` + samplePubKey + `"],"kinds":[1,30402],"#e":["` + otherID +
			`"],"#t":["go"],"#P":["` + samplePubKey + `"],"since":10,"until":20,"limit":0,` +
			`"search":"a \"quoted\" <bike>"}`},
		{"empty lists, which no event meets", nostr.Filter{IDs: []string{}, Kinds: []nostr.Kind{},
			Tags: map[string][]string{"t": nil, "g": {}}}, `{"ids":[],"kinds":[],"#g":[],"#t":[]}`},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, err := test.filter.MarshalJSON()
			if err != nil {
				t.Fatalf("MarshalJSON: %v", err)
			}
			if string(got) != test.want {
				t.Fatalf("MarshalJSON:\n got %s\nwant %s", got, test.want)
			}
			read, err := nostr.ParseFilter(got)
			if err != nil {
				t.Fatalf("ParseFilter of what it wrote: %v", err)
			}
			for _, e := range []nostr.Event{{ID: sampleID, PubKey: samplePubKey, Kind: 1, CreatedAt: 15,
				Tags: [][]string{{"e", otherID}, {"t", "go"}, {"P", samplePubKey}}}, {Kind: 1, CreatedAt: 15}} {
				if read.Matches(e) != test.filter.Matches(e) {
					t.Errorf("what it wrote reads back as a filter that matches %v otherwise", e.Tags)
				}
			}
		})
	}
}

// A filter that ParseFilter would refuse isn't written, so a client never sends a REQ the relay can't read.
func TestAFilterParseFilterRefusesIsntWritten(t *testing.T) {
	tooLate := int64(1 << 53)
	for name, filter := range map[string]nostr.Filter{
		"an ID that isn't hex":      {IDs: []string{"x"}},
		"a kind out of range":       {Kinds: []nostr.Kind{70000}},
		"a tag name of two letters": {Tags: map[string][]string{"ab": {"go"}}},
		"a tag name that's a digit": {Tags: map[string][]string{"1": {"go"}}},
		"a p value that isn't hex":  {Tags: map[string][]string{"p": {"x"}}},
		"a since out of range":      {Since: &tooLate},
	} {
		if written, err := json.Marshal(filter); err == nil {
			t.Errorf("%s: written as %s, want a refusal", name, written)
		}
		if _, err := filter.MarshalJSON(); !errors.As(err, new(strict.Errors)) {
			t.Errorf("%s: MarshalJSON returned %v, want ParseFilter's refusal", name, err)
		}
	}
}
