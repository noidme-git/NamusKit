package shape_test

import (
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

// size is a size rule with a set of limits for each of five kinds.
const size = `{"rule": "size", "options": {"limits": [
	{"kinds": [1], "maxContent": {"codepoints": 4}},
	{"kinds": [2], "maxContent": {"bytes": 12}},
	{"kinds": [3], "maxTags": 2, "maxTagValues": 2, "maxTagValue": 8},
	{"kinds": [4], "maxBytes": 400},
	{"kinds": [5], "maxContent": {"codepoints": 2}, "maxTags": 0, "words": {"content": "the note is too long"}}
]}}`

func TestSizeCountsContentInItsUnit(t *testing.T) {
	// "ध" takes three bytes in UTF-8 and "🙂" four, one code point each.
	tests := []struct {
		name    string
		kind    nostr.Kind
		content string
		wants   string
	}{
		{"four code points of three bytes each, at the limit", 1, "धधधध", ""},
		{"five code points of three bytes each, over it", 1, "धधधधध",
			"invalid: content too large [size.content@content]"},
		{"four code points of four bytes each, at the limit", 1, "🙂🙂🙂🙂", ""},
		{"five letters, over the limit", 1, "abcde", "invalid: content too large [size.content@content]"},
		{"twelve bytes as four code points, at the limit", 2, "धधधध", ""},
		{"thirteen bytes, over it", 2, "धधधधa", "invalid: content too large [size.content@content]"},
		{"twelve bytes as three code points, at the limit", 2, "🙂🙂🙂", ""},
		{"thirteen bytes as four code points, over it", 2, "🙂🙂🙂a",
			"invalid: content too large [size.content@content]"},
		{"in the limits' own words", 5, "abc", "invalid: the note is too long [size.content@content]"},
		{"a kind no limits list", 6, strings.Repeat("ध", 1000), ""},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			c := built(t, true, size)
			event := nostr.Event{CreatedAt: now.Unix(), Kind: test.kind, Content: test.content}
			if got := answer(c, event, now); got != test.wants {
				t.Errorf("answered %q, want %q", got, test.wants)
			}
		})
	}
}

func TestSizeCountsTags(t *testing.T) {
	tests := []struct {
		name    string
		kind    nostr.Kind
		tags    [][]string
		content string
		wants   string
	}{
		{"two tags, at the limit", 3, [][]string{{"t", "a"}, {"t", "b"}}, "a", ""},
		{"three tags, over it", 3, [][]string{{"t", "a"}, {"t", "b"}, {"t", "c"}}, "a",
			"invalid: too many tags [size.tags]"},
		{"two values, at the limit", 3, [][]string{{"e", "a", "b"}}, "a", ""},
		{"three values, over it, naming the tag", 3, [][]string{{"e", "a", "b", "c"}}, "a",
			"invalid: a tag has too many values [size.tag-values@e]"},
		{"three values in a tag whose name a reason can't give", 3, [][]string{{"E", "a", "b", "c"}}, "a",
			"invalid: a tag has too many values [size.tag-values]"},
		{"a value of eight bytes, at the limit", 3, [][]string{{"t", "abcdefgh"}}, "a", ""},
		{"a value of nine bytes, over it, naming the tag", 3, [][]string{{"t", "abcdefghi"}}, "a",
			"invalid: a tag's value is too long [size.tag-value@t]"},
		{"a value of nine bytes as three code points, over it", 3, [][]string{{"t", "धधध"}}, "a",
			"invalid: a tag's value is too long [size.tag-value@t]"},
		{"a value of nine bytes in a tag whose name a reason can't give", 3, [][]string{{"T", "abcdefghi"}}, "a",
			"invalid: a tag's value is too long [size.tag-value]"},
		{"a name of eight bytes, at the limit, named", 3, [][]string{{"abcdefgh", "abcdefghi"}}, "a",
			"invalid: a tag's value is too long [size.tag-value@abcdefgh]"},
		{"a name of nine bytes, over it, which it doesn't repeat", 3, [][]string{{"abcdefghi", "a"}}, "a",
			"invalid: a tag's value is too long [size.tag-value]"},
		{"the first tag at fault, in the event's order", 3, [][]string{{"t", "abcdefghi"}, {"e", "a", "b", "c"}}, "a",
			"invalid: a tag's value is too long [size.tag-value@t]"},
		{"no tags, where none are taken", 5, nil, "a", ""},
		{"one tag, where none are taken", 5, [][]string{{"t", "a"}}, "a", "invalid: too many tags [size.tags]"},
		{"content too large before too many tags", 5, [][]string{{"t", "a"}}, "abc",
			"invalid: the note is too long [size.content@content]"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			c := built(t, true, size)
			event := nostr.Event{CreatedAt: now.Unix(), Kind: test.kind, Tags: test.tags, Content: test.content}
			if got := answer(c, event, now); got != test.wants {
				t.Errorf("answered %q, want %q", got, test.wants)
			}
		})
	}
}

func TestSizeCountsTheEventAsNIP01SendsIt(t *testing.T) {
	// With no tags and a date of ten digits, an event's JSON takes 342 bytes beside its content's: {"id":"…64…",
	// "pubkey":"…64…","created_at":1700000000,"kind":4,"tags":[],"content":"","sig":"…128…"} with no space.
	tests := []struct {
		name    string
		content string
		wants   string
	}{
		{"400 bytes, at the limit", strings.Repeat("a", 58), ""},
		{"401 bytes, over it", strings.Repeat("a", 59), "invalid: event too large [size.bytes]"},
		{"401 bytes, a quote written as two", strings.Repeat("a", 57) + `"`, "invalid: event too large [size.bytes]"},
		{"401 bytes, a line's end written as two", strings.Repeat("a", 57) + "\n",
			"invalid: event too large [size.bytes]"},
		{"400 bytes with a three-byte letter", strings.Repeat("a", 55) + "ध", ""},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			c := built(t, true, size)
			event := nostr.Event{CreatedAt: now.Unix(), Kind: 4, Content: test.content}
			if got := answer(c, event, now); got != test.wants {
				t.Errorf("answered %q, want %q", got, test.wants)
			}
		})
	}
}

func TestSizeRefusesOptions(t *testing.T) {
	tests := []struct {
		name  string
		rule  string
		wants []string
	}{
		{"no limits", `{"rule": "size", "options": {"limits": []}}`,
			[]string{"$.rules[0].options.limits: no limits"}},
		{"a set of kinds with no limit", `{"rule": "size", "options": {"limits": [{"kinds": [1]}]}}`,
			[]string{"$.rules[0].options.limits[0]: no limits"}},
		{"content counted in two units, and in none", `{"rule": "size", "options": {"limits": [
			{"kinds": [1], "maxContent": {"bytes": 4, "codepoints": 4}}, {"kinds": [2], "maxContent": {}}]}}`,
			[]string{
				"$.rules[0].options.limits[0].maxContent: a length in one unit: bytes or codepoints",
				"$.rules[0].options.limits[1].maxContent: a length in one unit: bytes or codepoints",
			}},
		{"counts below 0", `{"rule": "size", "options": {"limits": [
			{"kinds": [1], "maxContent": {"codepoints": -1}, "maxTags": -1, "maxTagValues": -2}]}}`,
			[]string{
				"$.rules[0].options.limits[0].maxContent.codepoints: a count below 0",
				"$.rules[0].options.limits[0].maxTags: a count below 0",
				"$.rules[0].options.limits[0].maxTagValues: a count below 0",
			}},
		{"a size that isn't one", `{"rule": "size", "options": {"limits": [{"kinds": [1], "maxBytes": "16KB"}]}}`,
			[]string{"$.rules[0].options.limits[0].maxBytes: not a size: a whole number of bytes"}},
		{"a kind in two sets", `{"rule": "size", "options": {"limits": [
			{"kinds": [1], "maxTags": 1}, {"kinds": [1], "maxTags": 2}]}}`,
			[]string{"$.rules[0].options.limits[1].kinds[0]: a kind the rule lists twice"}},
		{"words a client can't read", `{"rule": "size", "options": {"limits": [
			{"kinds": [1], "maxTags": 1, "words": {"tagValues": "too many\tvalues"}}]}}`,
			[]string{"$.rules[0].options.limits[0].words.tagValues: " +
				"words that aren't one line a client reads as a reason's"}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			checkRefusals(t, nil, test.wants, test.rule)
		})
	}
}
