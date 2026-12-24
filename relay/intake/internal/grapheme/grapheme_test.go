package grapheme

import (
	"slices"
	"testing"
)

func TestCount(t *testing.T) {
	tests := []struct {
		name string
		text string
		want int
	}{
		{"nothing", "", 0},
		{"letters", "abc", 3},
		{"a line break of two code points", "a\r\nb", 3},
		{"a line feed, then a return", "\n\r", 2},
		{"a combining accent", "e\u0301", 1},
		{"an accent after a control", "\u0001\u0301", 2},
		{"a family joined by zero-width joiners", "\U0001F469\u200D\U0001F469\u200D\U0001F467\u200D\U0001F466", 1},
		{"a skin tone", "\U0001F44D\U0001F3FD", 1},
		{"a joiner after a letter", "a\u200Db", 2},
		{"two flags", "\U0001F1EE\U0001F1F3\U0001F1FA\U0001F1F8", 2},
		{"a flag and a lone indicator", "\U0001F1EE\U0001F1F3\U0001F1FA", 2},
		{"Hangul syllables", "\uD55C\uAD6D\uC5B4", 3},
		{"Hangul jamo making one syllable", "\u1100\u1161\u11A8", 1},
		{"a syllable and a trailing jamo", "\uAC00\u11A8", 1},
		{"Devanagari: a vowel sign", "\u0915\u093F", 1},
		{"Devanagari: a conjunct and its vowel sign", "\u0928\u094D\u0926\u0940", 1},
		{"Devanagari: a word of two", "\u0939\u093F\u0928\u094D\u0926\u0940", 2},
		{"Thai: a spacing mark", "\u0E01\u0E33", 1},
		{"a prepended number sign", "\u0600\u0661", 1},
		{"a byte that isn't UTF-8", "a\xffb", 3},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := Count(test.text); got != test.want {
				t.Errorf("Count(%+q) = %d; want %d", test.text, got, test.want)
			}
		})
	}
}

func TestClusters(t *testing.T) {
	text := "e\u0301\r\n\U0001F1EE\U0001F1F3x\u0928\u094D\u0926"
	want := []string{"e\u0301", "\r\n", "\U0001F1EE\U0001F1F3", "x", "\u0928\u094D\u0926"}
	if got := slices.Collect(Clusters(text)); !slices.Equal(got, want) {
		t.Errorf("%+q; want %+q", got, want)
	}
	for cluster := range Clusters(text) {
		if cluster != want[0] {
			t.Errorf("stopped at %+q; want the first, %+q", cluster, want[0])
		}
		break
	}
}
