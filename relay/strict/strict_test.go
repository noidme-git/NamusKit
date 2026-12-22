package strict_test

import (
	"encoding/json"
	"errors"
	"reflect"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/strict"
)

// owner is embedded in profile, so its key is one of profile's.
type owner struct {
	Owner string `json:"owner"`
}

// even is a number its own decoder refuses when it's odd.
type even int

func (e *even) UnmarshalJSON(data []byte) error {
	var n int
	if err := json.Unmarshal(data, &n); err != nil {
		return err
	}
	if n%2 != 0 {
		return errors.New("odd")
	}
	*e = even(n)
	return nil
}

type rule struct {
	ID    string     `json:"id"`
	Kind  int        `json:"kind"`
	Limit uint8      `json:"limit"`
	Share float64    `json:"share"`
	On    bool       `json:"on"`
	Tags  [][]string `json:"tags"`
	Step  even       `json:"step"`
	Pair  [2]int     `json:"pair"`
}

type profile struct {
	owner
	V       int                 `json:"v"`
	Name    string              `json:"name"`
	Rules   []rule              `json:"rules"`
	Sets    map[string][]string `json:"sets"`
	Extra   json.RawMessage     `json:"extra"`
	Note    *string             `json:"note"`
	Seed    []byte              `json:"seed"`
	Ignored string              `json:"-"`
}

func TestDecodeFile(t *testing.T) {
	tests := []struct {
		name  string
		input string
		want  strict.Errors
	}{
		{"a clean file", `{"v":1,"name":"base","owner":"ops","rules":[{"id":"kind","kind":1,"limit":3,"share":0.5,` +
			`"on":true,"tags":[["k","1"]],"step":2,"pair":[1,2]}],"sets":{"a":["x"]},"extra":{"any":[1,{"b":null}]},` +
			`"note":null,"seed":"AQI="}`, nil},
		{"an unknown key", `{"v":1,"nmae":"x"}`, strict.Errors{{Path: "$.nmae", Problem: strict.UnknownKey}}},
		{"an unknown key, deep", `{"v":1,"rules":[{"id":"a"},{"idd":"b"}]}`,
			strict.Errors{{Path: "$.rules[1].idd", Problem: strict.UnknownKey}}},
		{"a field encoding/json skips", `{"v":1,"Ignored":"x"}`,
			strict.Errors{{Path: "$.Ignored", Problem: strict.UnknownKey}}},
		{"a key in another case", `{"v":1,"Name":"x"}`,
			strict.Errors{{Path: "$.Name", Problem: strict.KeyInAnotherCase}}},
		{"a Kelvin sign for a k", `{"v":1,"rules":[{"\u212aind":1}]}`,
			strict.Errors{{Path: `$.rules[0]["\u212aind"]`, Problem: strict.KeyInAnotherCase}}},
		{"a key given twice", `{"v":1,"v":2}`, strict.Errors{{Path: "$.v", Problem: strict.DuplicateKey}}},
		{"a key given twice, spelt another way", `{"v":1,"\u0076":2}`,
			strict.Errors{{Path: "$.v", Problem: strict.DuplicateKey}}},
		{"a key given twice in a map", `{"v":1,"sets":{"a":[],"a":[]}}`,
			strict.Errors{{Path: "$.sets.a", Problem: strict.DuplicateKey}}},
		{"a key given twice where any key goes", `{"v":1,"extra":{"x":[{"y":1,"y":2}]}}`,
			strict.Errors{{Path: "$.extra.x[0].y", Problem: strict.DuplicateKey}}},
		{"a key given twice under an unknown key", `{"v":1,"odd":{"y":1,"y":2}}`, strict.Errors{
			{Path: "$.odd", Problem: strict.UnknownKey}, {Path: "$.odd.y", Problem: strict.DuplicateKey},
		}},
		{"no v", `{"name":"x"}`, strict.Errors{{Path: "$", Problem: strict.MissingVersion}}},
		{"v in another case", `{"V":1}`, strict.Errors{
			{Path: "$.V", Problem: strict.KeyInAnotherCase}, {Path: "$", Problem: strict.MissingVersion},
		}},
		{"not an object", `[]`, strict.Errors{
			{Path: "$", Problem: strict.WrongType}, {Path: "$", Problem: strict.MissingVersion},
		}},
		{"values of the wrong type", `{"v":1,"name":5,"rules":{},"sets":{"a":"x"},"note":3,"seed":[1]}`,
			strict.Errors{
				{Path: "$.name", Problem: strict.WrongType},
				{Path: "$.rules", Problem: strict.WrongType},
				{Path: "$.sets.a", Problem: strict.WrongType},
				{Path: "$.note", Problem: strict.WrongType},
				{Path: "$.seed", Problem: strict.WrongType},
			}},
		{"null where a value can't be", `{"v":1,"name":null,"rules":[null]}`, strict.Errors{
			{Path: "$.name", Problem: strict.WrongType}, {Path: "$.rules[0]", Problem: strict.WrongType},
		}},
		{"numbers their fields can't hold", `{"v":1,"rules":[{"kind":1.5,"limit":256,"share":1e400},` +
			`{"kind":1e2,"limit":-1}]}`, strict.Errors{
			{Path: "$.rules[0].kind", Problem: strict.BadNumber},
			{Path: "$.rules[0].limit", Problem: strict.BadNumber},
			{Path: "$.rules[0].share", Problem: strict.BadNumber},
			{Path: "$.rules[1].kind", Problem: strict.BadNumber},
			{Path: "$.rules[1].limit", Problem: strict.BadNumber},
		}},
		{"an array of another length", `{"v":1,"rules":[{"pair":[1,2,3]}]}`,
			strict.Errors{{Path: "$.rules[0].pair", Problem: strict.WrongType}}},
		{"values their types refuse", `{"v":1,"rules":[{"step":3}],"seed":"not base64!"}`, strict.Errors{
			{Path: "$.rules[0].step", Problem: strict.ValueRefused}, {Path: "$.seed", Problem: strict.ValueRefused},
		}},
		{"every error at once, in the document's order", `{"name":"x","Name":"y","q":1,"rules":[{"id":"a","id":"b"}]}`,
			strict.Errors{
				{Path: "$.Name", Problem: strict.KeyInAnotherCase},
				{Path: "$.q", Problem: strict.UnknownKey},
				{Path: "$.rules[0].id", Problem: strict.DuplicateKey},
				{Path: "$", Problem: strict.MissingVersion},
			}},
		{"a key with a line break, quoted in its path", "{\"v\":1,\"a\\nb\":1}",
			strict.Errors{{Path: `$["a\nb"]`, Problem: strict.UnknownKey}}},
		{"a second value", `{"v":1} {"v":1}`, strict.Errors{{Path: "$", Problem: strict.TrailingData}}},
		{"text after the value", `{"v":1}x`, strict.Errors{{Path: "$", Problem: strict.TrailingData}}},
		{"cut short", `{"v":1,"rules":[{"id":`, strict.Errors{{Path: "$.rules[0].id", Problem: strict.Syntax}}},
		{"empty", ``, strict.Errors{{Path: "$", Problem: strict.Syntax}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			var got profile
			err := strict.DecodeFile([]byte(test.input), &got)
			if test.want == nil {
				if err != nil {
					t.Fatalf("refused a clean file: %v", err)
				}
				return
			}
			var refusals strict.Errors
			if !errors.As(err, &refusals) {
				t.Fatalf("got %v, want %v", err, test.want)
			}
			if !slices.Equal(refusals, test.want) {
				t.Errorf("got %v\nwant %v", refusals, test.want)
			}
		})
	}
}

func TestDecodeFileStoresWhatTheFileSays(t *testing.T) {
	input := `{"v":1,"name":"base","owner":"ops","rules":[{"id":"kind","kind":1,"limit":3,"share":0.5,"on":true,` +
		`"tags":[["k","1"]],"step":2,"pair":[1,2]}],"sets":{"a":["x"]},"extra":{"any":[1]},"seed":"AQI="}`
	want := profile{
		owner: owner{Owner: "ops"},
		V:     1,
		Name:  "base",
		Rules: []rule{{ID: "kind", Kind: 1, Limit: 3, Share: 0.5, On: true, Tags: [][]string{{"k", "1"}}, Step: 2,
			Pair: [2]int{1, 2}}},
		Sets:  map[string][]string{"a": {"x"}},
		Extra: json.RawMessage(`{"any":[1]}`),
		Seed:  []byte{1, 2},
	}
	var got profile
	if err := strict.DecodeFile([]byte(input), &got); err != nil {
		t.Fatal(err)
	}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("got %+v\nwant %+v", got, want)
	}
}

func TestARefusedDocumentStoresNothing(t *testing.T) {
	got := profile{Name: "before"}
	if err := strict.DecodeFile([]byte(`{"v":2,"name":"after","q":1}`), &got); err == nil {
		t.Fatal("took an unknown key")
	}
	if got.Name != "before" || got.V != 0 {
		t.Errorf("stored part of a refused document: %+v", got)
	}
}

func TestFieldsAFileLeavesOutKeepTheirValues(t *testing.T) {
	got := profile{Name: "default"}
	if err := strict.DecodeFile([]byte(`{"v":1}`), &got); err != nil {
		t.Fatal(err)
	}
	if got.Name != "default" || got.V != 1 {
		t.Errorf("got %+v", got)
	}
}

func TestDecodeTakesAValueWithoutV(t *testing.T) {
	type event struct {
		ID   string `json:"id"`
		Kind int    `json:"kind"`
	}
	var got event
	if err := strict.Decode([]byte(`{"id":"a","kind":1}`), &got); err != nil {
		t.Fatal(err)
	}
	if got != (event{ID: "a", Kind: 1}) {
		t.Errorf("got %+v", got)
	}
	err := strict.Decode([]byte(`{"id":"a","ID":"b","kind":1,"kind":2}`), &got)
	want := strict.Errors{{Path: "$.ID", Problem: strict.KeyInAnotherCase}, {Path: "$.kind", Problem: strict.DuplicateKey}}
	var refusals strict.Errors
	if !errors.As(err, &refusals) || !slices.Equal(refusals, want) {
		t.Errorf("got %v, want %v", err, want)
	}
}

func TestErrorsReadAsOneLine(t *testing.T) {
	err := strict.DecodeFile([]byte("{\"q\":1,\"a\\nb\":2}"), &profile{})
	if err == nil {
		t.Fatal("took unknown keys")
	}
	const want = `$.q: unknown key; $["a\nb"]: unknown key; $: no "v"`
	if got := err.Error(); got != want || strings.Contains(got, "\n") {
		t.Errorf("got %q, want %q", got, want)
	}
}

func TestDecodeNeedsAPointer(t *testing.T) {
	var target profile
	var invalid *json.InvalidUnmarshalError
	if err := strict.Decode([]byte(`{}`), target); !errors.As(err, &invalid) {
		t.Errorf("got %v, want an InvalidUnmarshalError", err)
	}
}
