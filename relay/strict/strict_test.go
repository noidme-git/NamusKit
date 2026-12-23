package strict_test

import (
	"encoding/json"
	"errors"
	"fmt"
	"reflect"
	"slices"
	"strconv"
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
	err := strict.DecodeFile([]byte(`{"v":1,"halves":[2,3,"x"]}`), &got)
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
	err := strict.Decode([]byte(`{"pairs":[[{"a":1}],[{"a":1},{"a":"x","b":2}]]}`), &got)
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
