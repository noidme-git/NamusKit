package query_test

import (
	"errors"
	"reflect"
	"strconv"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/search/query"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// numbered gives count words or extensions, each a pattern and its number, apart by spaces: numbered("w", 3) is
// "w0 w1 w2".
func numbered(pattern string, count int) string {
	parts := make([]string, count)
	for index := range parts {
		parts[index] = pattern + strconv.Itoa(index)
	}
	return strings.Join(parts, " ")
}

// chained gives count phrases of two words, each sharing a word with the next, over count + 1 words: chained(2) is
// `"w0 w1" "w1 w2"`.
func chained(count int) string {
	phrases := make([]string, count)
	for index := range phrases {
		phrases[index] = `"w` + strconv.Itoa(index) + " w" + strconv.Itoa(index+1) + `"`
	}
	return strings.Join(phrases, " ")
}

// A query holds at most the limits' words and extensions, 16 of each by default. The words are those an index
// looks up: each word of the text once, and each word of each phrase, so a word in a phrase and out, or in two
// phrases, counts in each, and a word or a phrase given again counts once. Every key:value counts as an extension,
// known or not, so an unknown one costs what a known one does, though it changes nothing.
func TestParseKeepsTheLimits(t *testing.T) {
	tests := []struct {
		name   string
		limits query.Limits
		search string
		want   error // nil: read
	}{
		{"16 words", query.Limits{}, numbered("w", 16), nil},
		{"17 words", query.Limits{}, numbered("w", 17), query.ErrTooManyWords},
		{"one word 40 times", query.Limits{}, strings.Repeat("bike ", 40), nil},
		{"16 words in phrases", query.Limits{}, `"` + numbered("w", 8) + `" "` + numbered("v", 8) + `"`, nil},
		{"17 words in phrases and out", query.Limits{}, numbered("w", 10) + ` "` + numbered("v", 7) + `"`,
			query.ErrTooManyWords},
		{"a word in a phrase and out counts in each", query.Limits{}, numbered("w", 16) + ` "w0 w1"`,
			query.ErrTooManyWords},
		{"a word in a phrase and out, 16 in all", query.Limits{}, numbered("w", 14) + ` "w0 w1"`, nil},
		{"a phrase of one word is a word", query.Limits{}, numbered("w", 16) + ` "w0"`, nil},
		{"8 phrases of 2 words, 16 in all", query.Limits{}, chained(8), nil},
		{"9 phrases of 2 words, over 10 words", query.Limits{}, chained(9), query.ErrTooManyWords},
		{"phrases over 2 words, 16 in all", query.Limits{}, `"a b" "b a" "a a" "b b" "a a b" "a b a" a b`, nil},
		{"phrases over 2 words, 17 in all", query.Limits{}, `"a b" "b a" "a a" "b b" "a a b" "a b a" "b a a"`,
			query.ErrTooManyWords},
		{"a phrase of one word 16 times", query.Limits{}, `"` + strings.Repeat("a ", 16) + `"`, nil},
		{"a phrase of one word 17 times", query.Limits{}, `"` + strings.Repeat("a ", 17) + `"`,
			query.ErrTooManyWords},
		{"a phrase of one word 40,000 times", query.Limits{}, `"` + strings.Repeat("a ", 40_000) + `"`,
			query.ErrTooManyWords},
		{"one phrase 40 times", query.Limits{}, strings.Repeat(`"red bike" `, 40), nil},
		{"a phrase of 16 words twice", query.Limits{}, strings.Repeat(`"`+numbered("w", 16)+`" `, 2), nil},
		{"a limit of 3 words, a phrase of 2 and a word", query.Limits{Words: 3}, `"red bike" red`, nil},
		{"a limit of 3 words, a phrase of 2 and 2 words", query.Limits{Words: 3}, `"red bike" red frame`,
			query.ErrTooManyWords},
		{"16 extensions", query.Limits{}, numbered("include:s", 16), nil},
		{"17 extensions", query.Limits{}, numbered("include:s", 17), query.ErrTooManyExtensions},
		{"16 extensions it doesn't know", query.Limits{}, numbered("lang:x", 16), nil},
		{"17 extensions it doesn't know", query.Limits{}, numbered("lang:x", 17), query.ErrTooManyExtensions},
		{"16 known and unknown", query.Limits{}, numbered("include:s", 8) + " " + numbered("lang:x", 8), nil},
		{"17 known and unknown", query.Limits{}, numbered("include:s", 9) + " " + numbered("lang:x", 8),
			query.ErrTooManyExtensions},
		{"words don't count as extensions", query.Limits{}, numbered("w", 16) + " " + numbered("include:s", 16), nil},
		{"a limit of 2 words", query.Limits{Words: 2}, "red bike frame", query.ErrTooManyWords},
		{"a limit of 2 words, kept", query.Limits{Words: 2}, "red bike sort:new", nil},
		{"a limit of 1 extension", query.Limits{Extensions: 1}, "sort:new lang:en", query.ErrTooManyExtensions},
		{"a limit of 1 extension, kept", query.Limits{Extensions: 1}, "red bike sort:new", nil},
		{"a limit of 40 words", query.Limits{Words: 40}, numbered("w", 40), nil},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParse", []byte(test.search))
			_, err := newParser(t, test.limits).Parse(searching(test.search))
			if !errors.Is(err, test.want) || test.want == nil && err != nil {
				t.Errorf("Parse = %v, want %v", err, test.want)
			}
		})
	}
}

// An extension Parse doesn't know is ignored: the query is the one without it.
func TestParseIgnoresUnknownExtensions(t *testing.T) {
	parser := newParser(t, query.Limits{})
	testkit.CheckSeeds(t, "FuzzParse", []byte("red bike sort:new near:tdr1wx"))
	plain, err := parser.Parse(searching("red bike sort:new near:tdr1wx"))
	if err != nil {
		t.Fatalf("Parse: %v", err)
	}
	for _, unknown := range []string{"lang:en", "domain:example.com", "nsfw:false", "include2:sold", "sorted:new",
		"x:", "a-b:c:d", "spam:"} {
		testkit.CheckSeeds(t, "FuzzParse", []byte("red "+unknown+" bike sort:new near:tdr1wx"))
		got, err := parser.Parse(searching("red " + unknown + " bike sort:new near:tdr1wx"))
		if err != nil || !reflect.DeepEqual(got, plain) {
			t.Errorf("with %q: %v, %v; want the query without it, %v", unknown, fields(got), err, fields(plain))
		}
	}
}

// The limits come from configuration: a profile gives them as JSON, read strictly, and a zero field keeps its
// default, which Limits gives back so a relay can publish them.
func TestLimitsFromConfiguration(t *testing.T) {
	tests := []struct {
		name string
		json string
		want query.Limits
	}{
		{"none given: the defaults", `{}`, query.Limits{Words: 16, Extensions: 16,
			Area: query.AreaLimits{Cells: 64, Shortest: 3, Longest: 6}}},
		{"every one given", `{"words":8,"extensions":4,"area":{"cells":40,"shortest":4,"longest":5}}`,
			query.Limits{Words: 8, Extensions: 4, Area: query.AreaLimits{Cells: 40, Shortest: 4, Longest: 5}}},
		{"some given", `{"words":32,"area":{"cells":49}}`, query.Limits{Words: 32, Extensions: 16,
			Area: query.AreaLimits{Cells: 49, Shortest: 3, Longest: 6}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			var limits query.Limits
			if err := strict.Decode([]byte(test.json), &limits); err != nil {
				t.Fatalf("strict.Decode: %v", err)
			}
			parser, err := query.NewParser(lowerWords, limits)
			if err != nil {
				t.Fatalf("NewParser: %v", err)
			}
			if got := parser.Limits(); got != test.want {
				t.Errorf("Limits() = %+v, want %+v", got, test.want)
			}
		})
	}
	var limits query.Limits
	if err := strict.Decode([]byte(`{"word":8}`), &limits); err == nil {
		t.Errorf("strict.Decode took a key the limits don't have")
	}
}

// Limits no query can keep are refused.
func TestNewParserRefusesLimits(t *testing.T) {
	for _, limits := range []query.Limits{
		{Words: -1},
		{Extensions: -1},
		{Area: query.AreaLimits{Cells: -1}},
		{Area: query.AreaLimits{Shortest: 6, Longest: 3}},
	} {
		if _, err := query.NewParser(lowerWords, limits); !errors.Is(err, query.ErrLimits) {
			t.Errorf("NewParser(%+v) = %v, want ErrLimits", limits, err)
		}
	}
}
