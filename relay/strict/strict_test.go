package strict_test

import (
	"encoding/json"
	"errors"
	"fmt"
	"reflect"
	"slices"
	"strconv"
	"strings"
	"sync"
	"testing"

	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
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
			testkit.CheckSeeds(t, "FuzzDecode", []byte(test.input))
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
	refused := []byte(`{"v":2,"name":"after","q":1}`)
	testkit.CheckSeeds(t, "FuzzDecode", refused)
	if err := strict.DecodeFile(refused, &got); err == nil {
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
	twice := []byte(`{"id":"a","ID":"b","kind":1,"kind":2}`)
	testkit.CheckSeeds(t, "FuzzDecode", twice)
	err := strict.Decode(twice, &got)
	want := strict.Errors{{Path: "$.ID", Problem: strict.KeyInAnotherCase}, {Path: "$.kind", Problem: strict.DuplicateKey}}
	var refusals strict.Errors
	if !errors.As(err, &refusals) || !slices.Equal(refusals, want) {
		t.Errorf("got %v, want %v", err, want)
	}
}

func TestErrorsReadAsOneLine(t *testing.T) {
	unknown := []byte("{\"q\":1,\"a\\nb\":2}")
	testkit.CheckSeeds(t, "FuzzDecode", unknown)
	err := strict.DecodeFile(unknown, &profile{})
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

// half is a number that decodes itself to its half, and refuses an odd number with a problem of its own.
type half int

const oddNumber strict.Problem = "odd number"

func (h *half) UnmarshalJSON(data []byte) error {
	n, err := strconv.Atoi(string(data))
	if err != nil {
		return err
	}
	if n%2 != 0 {
		return fmt.Errorf("half of %d: %w", n, oddNumber)
	}
	*h = half(n / 2)
	return nil
}

// halves is a document of numbers that decode themselves, beside text of other kinds.
type halves struct {
	V      int               `json:"v"`
	Name   string            `json:"name"`
	Halves []half            `json:"halves"`
	Words  map[string]string `json:"words"`
	Extra  json.RawMessage   `json:"extra"`
}

func TestAValueThatDecodesItselfNamesItsProblem(t *testing.T) {
	var got halves
	odd := []byte(`{"v":1,"halves":[2,3,"x"]}`)
	testkit.CheckSeeds(t, "FuzzDecode", odd)
	err := strict.DecodeFile(odd, &got)
	want := strict.Errors{{Path: "$.halves[1]", Problem: oddNumber}, {Path: "$.halves[2]", Problem: strict.ValueRefused}}
	var refusals strict.Errors
	if !errors.As(err, &refusals) || !slices.Equal(refusals, want) {
		t.Fatalf("got %v, want %v", err, want)
	}
	if strings.Contains(err.Error(), "half of") {
		t.Errorf("repeated what the value's own error says: %q", err)
	}
	err = strict.DecodeFile([]byte(`{"v":1,"halves":[2,4]}`), &got)
	if err != nil || !slices.Equal(got.Halves, []half{1, 2}) {
		t.Errorf("got %v, %v", got.Halves, err)
	}
}

func TestRefuseText(t *testing.T) {
	const hidden strict.Problem = "hidden text"
	isHidden := func(text string) bool { return strings.Contains(text, "hush") || text == "42" }
	tests := []struct {
		name  string
		input string
		want  strict.Errors
	}{
		{"nothing to refuse", `{"v":1,"name":"x","halves":[2],"words":{"a":"b"},"extra":[1,"y",{"z":true}]}`, nil},
		{"a string", `{"v":1,"name":"a hush b"}`, strict.Errors{{Path: "$.name", Problem: hidden}}},
		{"a string spelt with escapes", `{"v":1,"name":"h\u0075sh"}`, strict.Errors{{Path: "$.name", Problem: hidden}}},
		{"a number", `{"v":1,"extra":[1,42]}`, strict.Errors{{Path: "$.extra[1]", Problem: hidden}}},
		{"deep where any value goes", `{"v":1,"extra":{"a":[{"b":"hush"}]}}`,
			strict.Errors{{Path: "$.extra.a[0].b", Problem: hidden}}},
		{"a value that decodes itself, which is then not given it", `{"v":1,"halves":[42]}`,
			strict.Errors{{Path: "$.halves[0]", Problem: hidden}}},
		{"a key, kept out of its path", `{"v":1,"words":{"hush":"x"}}`,
			strict.Errors{{Path: "$.words[?]", Problem: hidden}}},
		{"a value under a refused key", `{"v":1,"extra":{"hush":["hush"]}}`, strict.Errors{
			{Path: "$.extra[?]", Problem: hidden}, {Path: "$.extra[?][0]", Problem: hidden},
		}},
		{"an unknown key, kept out of its other refusals", `{"v":1,"hush":1,"hush":2}`, strict.Errors{
			{Path: "$[?]", Problem: hidden}, {Path: "$[?]", Problem: strict.UnknownKey},
			{Path: "$[?]", Problem: hidden}, {Path: "$[?]", Problem: strict.DuplicateKey},
			{Path: "$[?]", Problem: strict.UnknownKey},
		}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			var got halves
			err := strict.DecodeFile([]byte(test.input), &got, strict.RefuseText(hidden, isHidden))
			if test.want == nil {
				if err != nil {
					t.Fatalf("refused a clean file: %v", err)
				}
				return
			}
			testkit.CheckSeeds(t, "FuzzDecode", []byte(test.input))
			var refusals strict.Errors
			if !errors.As(err, &refusals) || !slices.Equal(refusals, test.want) {
				t.Fatalf("got %v\nwant %v", err, test.want)
			}
			if strings.Contains(err.Error(), "hush") {
				t.Errorf("repeated the text it refused: %q", err)
			}
		})
	}
	if err := strict.DecodeFile([]byte(`{"v":1,"name":"hush"}`), &halves{}); err != nil {
		t.Errorf("refused text with no option asking it to: %v", err)
	}
}

// deep is n arrays, one inside the next, around inner, closed when isClosed.
func deep(n int, inner string, isClosed bool) string {
	text := strings.Repeat("[", n) + inner
	if isClosed {
		text += strings.Repeat("]", n)
	}
	return text
}

// anything is a document with a field that holds any value.
type anything struct {
	Any any `json:"any"`
}

// A value nested inside more than 128 arrays and objects is refused where it starts, and nothing after it is read, so
// a document can't make the walk go deeper than that, however deep it is written.
func TestDecodeStopsPastTheDeepestNesting(t *testing.T) {
	deepObjects := strings.Repeat(`{"a":`, 129) + "1" + strings.Repeat("}", 129)
	tests := []struct {
		name   string
		input  string
		target any
		want   strict.Errors // nil: the document is read
	}{
		{"128 arrays", deep(128, "1", true), new(any), nil},
		{"129 arrays", deep(129, "1", true), new(any),
			strict.Errors{{Path: "$" + strings.Repeat("[0]", 128), Problem: strict.TooDeep}}},
		{"129 objects", deepObjects, new(any),
			strict.Errors{{Path: "$" + strings.Repeat(".a", 128), Problem: strict.TooDeep}}},
		{"100,000 arrays, never closed: read no further than 128", deep(100_000, "", false), new(any),
			strict.Errors{{Path: "$" + strings.Repeat("[0]", 128), Problem: strict.TooDeep}}},
		{"under a field", `{"any":` + deep(128, "", false), new(anything),
			strict.Errors{{Path: "$.any" + strings.Repeat("[0]", 127), Problem: strict.TooDeep}}},
		{"in a value that decodes itself", `{"v":1,"extra":` + deep(129, "1", true) + `}`, new(profile),
			strict.Errors{{Path: "$.extra" + strings.Repeat("[0]", 127), Problem: strict.TooDeep}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			err := strict.Decode([]byte(test.input), test.target)
			if test.want == nil {
				if err != nil {
					t.Fatalf("refused: %v", err)
				}
				return
			}
			testkit.CheckSeeds(t, "FuzzDecode", []byte(test.input))
			var refusals strict.Errors
			if !errors.As(err, &refusals) {
				t.Fatalf("got %T, want %d refusals", err, len(test.want))
			}
			// A refusal's path can be as long as the nesting, so only its length and problem are shown.
			if !slices.Equal(refusals, test.want) {
				for _, refusal := range refusals {
					t.Errorf("got a path of %d characters: %s", len(refusal.Path), refusal.Problem)
				}
				t.Errorf("want a path of %d characters: %s", len(test.want[0].Path), test.want[0].Problem)
			}
		})
	}
}

// A document that breaks rules many times gives MaximumRefusals refusals and then TooManyRefusals where the next one
// is, and nothing after that place is read, so its refusals stay few however many rules it breaks.
func TestDecodeStopsAtTheMostRefusals(t *testing.T) {
	duplicates := func(n int) string { return `{"a":1` + strings.Repeat(`,"a":1`, n) }
	most := slices.Repeat(strict.Errors{{Path: "$.a", Problem: strict.DuplicateKey}}, strict.MaximumRefusals)
	tests := []struct {
		name  string
		input string
		want  strict.Errors
	}{
		{"1,000 duplicate keys", duplicates(1000) + "}",
			append(slices.Clone(most), strict.Error{Path: "$.a", Problem: strict.TooManyRefusals})},
		{"the most there may be, every one given", duplicates(strict.MaximumRefusals) + "}", most},
		{"one more, then text that isn't JSON: not read", duplicates(strict.MaximumRefusals+1) + ",]",
			append(slices.Clone(most), strict.Error{Path: "$.a", Problem: strict.TooManyRefusals})},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzDecode", []byte(test.input))
			err := strict.Decode([]byte(test.input), &map[string]int{})
			var refusals strict.Errors
			if !errors.As(err, &refusals) {
				t.Fatalf("got %T, want %d refusals", err, len(test.want))
			}
			if !slices.Equal(refusals, test.want) {
				t.Errorf("got %d refusals, the last %v; want %d, the last %v", len(refusals), refusals[len(refusals)-1],
					len(test.want), test.want[len(test.want)-1])
			}
		})
	}
}

// A path is at most LongestPath bytes, whatever the keys: a long key is cut where its quoted text passes 64 bytes, and
// a long path keeps its first step and as many of its last as fit, with … for the steps between, so a refusal 127
// objects deep under keys of 65 accented letters (about 50 KB written whole) still names where it starts and ends.
func TestRefusalPathsStayShort(t *testing.T) {
	key := strings.Repeat("é", 65)
	input := strings.Repeat(`{"`+key+`":`, 127) + `{"z":1,"z":1,"z":1}` + strings.Repeat("}", 127)
	testkit.CheckSeeds(t, "FuzzDecode", []byte(input))
	err := strict.Decode([]byte(input), new(any))
	var refusals strict.Errors
	if !errors.As(err, &refusals) || len(refusals) != 2 {
		t.Fatalf("got %T with %d refusals, want 2", err, len(refusals))
	}
	// The key's quoted text keeps ten of its letters, each written \u00e9, which take 60 bytes: an eleventh would
	// pass 64.
	step := `["` + strings.Repeat(`\u00e9`, 10) + `\u2026"]`
	// "$", the first step and … leave 438 bytes: the last step, .z, and six steps before it.
	want := "$" + step + "…" + strings.Repeat(step, 6) + ".z"
	for _, refusal := range refusals {
		if refusal.Path != want || refusal.Problem != strict.DuplicateKey {
			t.Errorf("got %s at a path of %d bytes, starting %.24q; want %s at %d bytes, at most %d",
				refusal.Problem, len(refusal.Path), refusal.Path, strict.DuplicateKey, len(want), strict.LongestPath)
		}
	}
}

// A caller that checks a document's values gathers its refusals with a Collector, which keeps an Errors' bounds
// whatever paths the caller gives it, and stops where an Errors it passes on stopped.
func TestCollector(t *testing.T) {
	var empty strict.Collector
	if empty.Err() != nil || empty.IsFull() {
		t.Errorf("an empty collector: %v, full: %v; want nil, not full", empty.Err(), empty.IsFull())
	}
	paths := []struct {
		name string
		path string
		want string
	}{
		{"a short path, as it is", "$.tags[3]", "$.tags[3]"},
		{"a long path: its first step, …, and as many of its last as fit", "$" + strings.Repeat("[0]", 200),
			"$[0]…" + strings.Repeat("[0]", 168)},
		{"text that isn't a path, taken a character at a time", "$" + strings.Repeat("x", 10_000),
			"$x…" + strings.Repeat("x", 507)},
		{"one long step, cut", "$[" + strings.Repeat("1", 10_000) + "]", "$[" + strings.Repeat("1", 70) + "…"},
	}
	for _, test := range paths {
		t.Run(test.name, func(t *testing.T) {
			var refusals strict.Collector
			refusals.Refuse(test.path, strict.UnknownKey)
			want := strict.Errors{{Path: test.want, Problem: strict.UnknownKey}}
			if got, _ := refusals.Err().(strict.Errors); !slices.Equal(got, want) {
				t.Errorf("got %.60v, want %.60v", got, want)
			}
		})
	}
	var passedOn strict.Collector
	passedOn.Refuse("$.a", strict.TooManyRefusals)
	passedOn.Refuse("$.b", strict.WrongType)
	want := strict.Errors{{Path: "$.a", Problem: strict.TooManyRefusals}}
	if got, _ := passedOn.Err().(strict.Errors); !passedOn.IsFull() || !slices.Equal(got, want) {
		t.Errorf("after TooManyRefusals: got %v, full: %v; want %v, full", got, passedOn.IsFull(), want)
	}
}

// tree is objects inside objects under any keys: any other value in it is WrongType.
type tree map[string]tree

// treeStrictly is a tree that reads itself with Decode.
type treeStrictly struct{ value tree }

func (s *treeStrictly) UnmarshalJSON(data []byte) error {
	return strict.Decode(data, &s.value)
}

// branch is a document of any depth whose leaf reads itself strictly.
type branch struct {
	Next *branch       `json:"next"`
	Leaf *treeStrictly `json:"leaf"`
}

// A value that reads itself strictly gives refusals with paths of their own, which strict puts under the value's path.
// The path that joins them keeps within LongestPath too: the first step, …, and the last steps that fit.
func TestJoinedRefusalPathsStayShort(t *testing.T) {
	key := strings.Repeat("é", 65)
	leaf := strings.Repeat(`{"`+key+`":`, 60) + "1" + strings.Repeat("}", 60)
	input := strings.Repeat(`{"next":`, 60) + `{"leaf":` + leaf + "}" + strings.Repeat("}", 60)
	testkit.CheckSeeds(t, "FuzzDecode", []byte(input))
	err := strict.Decode([]byte(input), &branch{})
	var refusals strict.Errors
	if !errors.As(err, &refusals) || len(refusals) != 1 || refusals[0].Problem != strict.WrongType {
		t.Fatalf("got %v, want one WrongType", refusals)
	}
	// The leaf's own path, fitted, is its first step, … and its last six; the joined path keeps .leaf before them.
	path := refusals[0].Path
	step := `["` + strings.Repeat(`\u00e9`, 10) + `\u2026"]`
	if len(path) > strict.LongestPath || !strings.HasPrefix(path, "$.next…") ||
		!strings.HasSuffix(path, ".leaf"+step+"…"+strings.Repeat(step, 6)) {
		t.Errorf("got a path of %d bytes: %.40q … %q; want at most %d, from $.next to the leaf's last steps",
			len(path), path, path[max(0, len(path)-40):], strict.LongestPath)
	}
}

// weekday is a day a map's key names by its first three letters, in any case, read from text by its own decoder.
type weekday int

const notADay strict.Problem = "not a day"

func (w *weekday) UnmarshalText(text []byte) error {
	index := slices.Index([]string{"mon", "tue", "wed", "thu", "fri", "sat", "sun"}, strings.ToLower(string(text)))
	if index < 0 {
		return notADay
	}
	*w = weekday(index)
	return nil
}

// keyed holds maps with each kind of key encoding/json reads, and one it doesn't.
type keyed struct {
	Ints     map[int]string     `json:"ints"`
	Small    map[int8]string    `json:"small"`
	Unsigned map[uint16]string  `json:"unsigned"`
	Days     map[weekday]string `json:"days"`
	Names    map[string]string  `json:"names"`
	Ratios   map[float64]string `json:"ratios"`
}

// A map's keys are read as encoding/json reads them: an integer of the key type's size, text its own decoder takes,
// or any text for a string; and a map with keys of any other type is refused, even empty. Each refusal is at the key's
// path, and an integer given twice is one key, however it's written.
func TestDecodeReadsMapKeysAsEncodingJSONDoes(t *testing.T) {
	tests := []struct {
		name  string
		input string
		want  strict.Errors // nil: read, as encoding/json reads it
	}{
		{"every key encoding/json reads", `{"ints":{"-9":"a","+1":"b"},"small":{"-128":"c","127":"d"},` +
			`"unsigned":{"65535":"e"},"days":{"mon":"f"},"names":{"1.5":"g"}}`, nil},
		{"a key that isn't an integer", `{"ints":{"one":"a"}}`,
			strict.Errors{{Path: "$.ints.one", Problem: strict.WrongType}}},
		{"a key with a fraction", `{"ints":{"1.5":"a"}}`,
			strict.Errors{{Path: `$.ints["1.5"]`, Problem: strict.BadNumber}}},
		{"a key past its type's range", `{"small":{"128":"a"}}`,
			strict.Errors{{Path: `$.small["128"]`, Problem: strict.BadNumber}}},
		{"a negative key where keys are unsigned", `{"unsigned":{"-1":"a"}}`,
			strict.Errors{{Path: `$.unsigned["-1"]`, Problem: strict.BadNumber}}},
		{"a key its own type refuses", `{"days":{"mon":"a","funday":"b"}}`,
			strict.Errors{{Path: "$.days.funday", Problem: notADay}}},
		{"one integer given twice, written two ways", `{"ints":{"1":"a","01":"b"}}`,
			strict.Errors{{Path: `$.ints["01"]`, Problem: strict.DuplicateKey}}},
		{"one day given twice, in two cases its own decoder reads as one", `{"days":{"Mon":"a","mon":"b"}}`,
			strict.Errors{{Path: "$.days.mon", Problem: strict.DuplicateKey}}},
		{"keys of a type encoding/json can't read, even none", `{"ratios":{}}`,
			strict.Errors{{Path: "$.ratios", Problem: strict.WrongType}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			var got keyed
			err := strict.Decode([]byte(test.input), &got)
			if test.want == nil {
				var want keyed
				if jsonErr := json.Unmarshal([]byte(test.input), &want); err != nil || jsonErr != nil ||
					!reflect.DeepEqual(got, want) {
					t.Errorf("got %+v, %v; want %+v, as encoding/json reads it (%v)", got, err, want, jsonErr)
				}
				return
			}
			testkit.CheckSeeds(t, "FuzzDecode", []byte(test.input))
			var refusals strict.Errors
			if !errors.As(err, &refusals) || !slices.Equal(refusals, test.want) {
				t.Errorf("got %v, want %v", err, test.want)
			}
		})
	}
	// A key the caller's rules refuse isn't given to its type's decoder, as a value isn't.
	const hidden strict.Problem = "hidden text"
	hiddenKey := []byte(`{"days":{"hush":"a"}}`)
	testkit.CheckSeeds(t, "FuzzDecode", hiddenKey)
	err := strict.Decode(hiddenKey, &keyed{},
		strict.RefuseText(hidden, func(text string) bool { return text == "hush" }))
	want := strict.Errors{{Path: "$.days[?]", Problem: hidden}}
	var refusals strict.Errors
	if !errors.As(err, &refusals) || !slices.Equal(refusals, want) {
		t.Errorf("a key the caller's rules refuse: got %v, want %v", err, want)
	}
}

// pointed is a document whose fields hold values their caller may hold too: a pointer, a map, a slice, and a pointer in
// a field that takes any value; and a field tagged ",string", which strict doesn't take.
type pointed struct {
	Note  *string        `json:"note"`
	Sets  map[string]int `json:"sets"`
	List  []rule         `json:"list"`
	Any   any            `json:"any"`
	Count int            `json:"count,string"`
}

// When encoding/json refuses a document strict's own walk passes, such as a number for a field tagged ",string", which
// strict reads as its type's and encoding/json wants quoted, the document is refused and nothing is stored: not in v,
// and not in what its pointers, maps and slices hold, which encoding/json writes into as it goes, before it meets the
// value it refuses.
func TestARefusedDocumentWritesNothingItsFieldsHold(t *testing.T) {
	note := "before"
	got := pointed{Note: &note, Sets: map[string]int{"a": 1}, List: []rule{{ID: "before"}},
		Any: &owner{Owner: "before"}}
	input := `{"note":"after","sets":{"b":2},"list":[{"id":"after"}],"any":{"owner":"after"},"count":1}`
	testkit.CheckSeeds(t, "FuzzDecode", []byte(input))
	err := strict.Decode([]byte(input), &got)
	want := strict.Errors{{Path: "$", Problem: strict.ValueRefused}}
	var refusals strict.Errors
	if !errors.As(err, &refusals) || !slices.Equal(refusals, want) {
		t.Fatalf("got %v, want %v", err, want)
	}
	if note != "before" || *got.Note != "before" || len(got.Sets) != 1 || got.List[0].ID != "before" ||
		got.Any.(*owner).Owner != "before" {
		t.Errorf("wrote into what the fields hold: note %q, sets %v, list %+v, any %+v", *got.Note, got.Sets, got.List,
			got.Any)
	}
	if err := strict.Decode([]byte(`{"note":"after","sets":{"b":2}}`), &got); err != nil ||
		*got.Note != "after" || !reflect.DeepEqual(got.Sets, map[string]int{"a": 1, "b": 2}) ||
		got.List[0].ID != "before" || got.Any.(*owner).Owner != "before" {
		t.Errorf("a clean document: got %+v, %v", got, err)
	}
}

// extras is a part of a document's type that encoding/json leaves out, embedded with the tag "-".
type extras struct {
	At *int `json:"at"`
}

// kept is a document whose type holds, beside the one key it takes, fields encoding/json never sets: tagged "-", or
// unexported.
type kept struct {
	Name   string         `json:"name"`
	Lock   *sync.Mutex    `json:"-"`
	Counts map[string]int `json:"-"`
	Seen   []string       `json:"-"`
	extras `json:"-"`
	note   *string
}

// A field encoding/json never sets keeps what it holds after a clean Decode: the same pointer, map or slice, not a
// copy of it, which for a pointed-to lock would be a copy of its state.
func TestFieldsEncodingJSONNeverSetsKeepWhatTheyHold(t *testing.T) {
	at, note := 1, "before"
	before := kept{Lock: &sync.Mutex{}, Counts: map[string]int{"a": 1}, Seen: []string{"a"}, extras: extras{At: &at},
		note: &note}
	before.Lock.Lock()
	defer before.Lock.Unlock()
	got := before
	if err := strict.Decode([]byte(`{"name":"after"}`), &got); err != nil || got.Name != "after" {
		t.Fatalf("got %+v, %v", got, err)
	}
	tests := []struct {
		name        string
		got, before any
	}{
		{`a pointer tagged "-"`, got.Lock, before.Lock},
		{`a map tagged "-"`, got.Counts, before.Counts},
		{`a slice tagged "-"`, got.Seen, before.Seen},
		{`a pointer in an embedded struct tagged "-"`, got.At, before.At},
		{"an unexported pointer", got.note, before.note},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if reflect.ValueOf(test.got).Pointer() != reflect.ValueOf(test.before).Pointer() {
				t.Errorf("holds a copy of what it held")
			}
		})
	}
}

// Extra is a part of holder, embedded through a pointer, with a field of its own that takes any value.
type Extra struct {
	More any `json:"more"`
}

// holder is a document whose fields take any value: alone, in a list, in a map, through a pointer to an interface, in
// a struct it points to, and in one it embeds through a pointer.
type holder struct {
	*Extra
	Any   any            `json:"any"`
	List  []any          `json:"list"`
	Map   map[string]any `json:"map"`
	Point *any           `json:"point"`
	Inner *holder        `json:"inner"`
}

// A field that takes any value but holds a pointer that isn't nil is read as what that pointer points to, strictly, as
// encoding/json decodes into it there. A field that holds nothing, or a value that isn't a pointer, or a map's value or
// a list's past its end, which encoding/json makes new, takes any value.
func TestAFieldOfAnyValueIsReadAsThePointerItHolds(t *testing.T) {
	tests := []struct {
		name  string
		holds func() holder
		input string
		want  strict.Errors // nil: read, as encoding/json reads it
	}{
		{"a key in another case", func() holder { return holder{Any: &owner{}} }, `{"any":{"OWNER":"x"}}`,
			strict.Errors{{Path: "$.any.OWNER", Problem: strict.KeyInAnotherCase}}},
		{"a key its struct doesn't take", func() holder { return holder{Any: &owner{}} }, `{"any":{"owner":"x","x":1}}`,
			strict.Errors{{Path: "$.any.x", Problem: strict.UnknownKey}}},
		{"a number out of its field's range", func() holder { return holder{Any: &rule{}} }, `{"any":{"limit":256}}`,
			strict.Errors{{Path: "$.any.limit", Problem: strict.BadNumber}}},
		{"a value the type it points to refuses", func() holder { return holder{Any: new(even)} }, `{"any":3}`,
			strict.Errors{{Path: "$.any", Problem: strict.ValueRefused}}},
		{"in a list", func() holder { return holder{List: []any{&owner{}}} }, `{"list":[{"OWNER":"x"}]}`,
			strict.Errors{{Path: "$.list[0].OWNER", Problem: strict.KeyInAnotherCase}}},
		{"in a struct a pointer points to", func() holder { return holder{Inner: &holder{Any: &owner{}}} },
			`{"inner":{"any":{"OWNER":"x"}}}`,
			strict.Errors{{Path: "$.inner.any.OWNER", Problem: strict.KeyInAnotherCase}}},
		{"in a struct embedded through a pointer", func() holder { return holder{Extra: &Extra{More: &owner{}}} },
			`{"more":{"OWNER":"x"}}`, strict.Errors{{Path: "$.more.OWNER", Problem: strict.KeyInAnotherCase}}},
		{"what it points to, given", func() holder { return holder{Any: &owner{}} }, `{"any":{"owner":"x"}}`, nil},
		{"null", func() holder { return holder{Any: &owner{}} }, `{"any":null}`, nil},
		{"past the list's end", func() holder { return holder{List: []any{&owner{}}} },
			`{"list":[{"owner":"x"},{"OWNER":"y"}]}`, nil},
		{"a map's value", func() holder { return holder{Map: map[string]any{"k": &owner{}}} },
			`{"map":{"k":{"OWNER":"x"}}}`, nil},
		{"nothing held", func() holder { return holder{} }, `{"any":{"OWNER":"x"}}`, nil},
		{"a value held, not a pointer", func() holder { return holder{Any: owner{}} }, `{"any":{"OWNER":"x"}}`, nil},
		{"under an embedded pointer that is nil", func() holder { return holder{} }, `{"more":{"OWNER":"x"}}`, nil},
		{"a pointer to an interface", func() holder { return holder{Point: new(any)} }, `{"point":{"OWNER":"x"}}`, nil},
		{"a nil pointer to an interface", func() holder { return holder{} }, `{"point":{"OWNER":"x"}}`, nil},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got := test.holds()
			err := strict.Decode([]byte(test.input), &got)
			if test.want == nil {
				want := test.holds()
				if jsonErr := json.Unmarshal([]byte(test.input), &want); err != nil || jsonErr != nil ||
					!reflect.DeepEqual(got, want) {
					t.Errorf("got %+v, %v; want %+v, as encoding/json reads it (%v)", got, err, want, jsonErr)
				}
				return
			}
			testkit.CheckSeeds(t, "FuzzDecode", []byte(test.input))
			var refusals strict.Errors
			if !errors.As(err, &refusals) || !slices.Equal(refusals, test.want) {
				t.Errorf("got %v, want %v", err, test.want)
			}
		})
	}
	// encoding/json fills an interface that holds a pointer to itself anew, as any value, and so does strict.
	var itself any
	itself = &itself
	if err := strict.Decode([]byte(`{"OWNER":"x"}`), &itself); err != nil {
		t.Errorf("an interface that holds a pointer to itself: %v", err)
	}
}

// pairs is a list a type of its own reads strictly, as a Nostr event or filter does.
type pairs struct {
	values []struct {
		A int `json:"a"`
	}
}

func (p *pairs) UnmarshalJSON(data []byte) error {
	return strict.Decode(data, &p.values)
}

// A type that decodes itself through strict gives its refusals with their own paths, which strict puts under the
// value's path, so a caller learns which part of the value is wrong.
func TestAValueThatDecodesItselfStrictlyKeepsItsPaths(t *testing.T) {
	var got struct {
		Pairs []pairs `json:"pairs"`
	}
	pairsRefused := []byte(`{"pairs":[[{"a":1}],[{"a":1},{"a":"x","b":2}]]}`)
	testkit.CheckSeeds(t, "FuzzDecode", pairsRefused)
	err := strict.Decode(pairsRefused, &got)
	want := strict.Errors{
		{Path: "$.pairs[1][1].a", Problem: strict.WrongType}, {Path: "$.pairs[1][1].b", Problem: strict.UnknownKey},
	}
	var refusals strict.Errors
	if !errors.As(err, &refusals) || !slices.Equal(refusals, want) {
		t.Fatalf("got %v, want %v", err, want)
	}
	if err := strict.Decode([]byte(`{"pairs":[[{"a":1}],[]]}`), &got); err != nil || len(got.Pairs[0].values) != 1 {
		t.Errorf("got %+v, %v", got, err)
	}
}
