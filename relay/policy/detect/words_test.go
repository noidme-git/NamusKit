package detect_test

import (
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/policy/detect"
)

// wordsScreen is a screen with one words detector, of class listed, reading the list words.en, whose entries are
// given as JSON.
func wordsScreen(entries string) string {
	return `{"v": 1, "detectors": [{"id": "words", "type": "words", "class": "listed", "lists": ["words.en"]}],
"lists": {"words.en": [` + entries + `]}}`
}

// A words detector finds its lists' entries on the folded text, each by its mode: a token as a whole word, a phrase
// as whole words in order with only separators between them, a prefix at the start of a word, and a skeleton as a word
// with each run of one character written once. A finding carries its entry's class, or its detector's.
func TestWords(t *testing.T) {
	devanagari := "\u0939\u093f\u0902\u0926\u0940"
	typedWithAVirama := "\u0939\u093f\u0928\u094d\u0926\u0940"
	tests := []struct {
		name, entries, text string
		want                []string
	}{
		{"a token, folded as the text is", `{"text": "cafe", "mode": "token"}`, "Meet at the CAFÉ.",
			[]string{"words/listed @12-17"}},
		{"a token only as a whole word", `{"text": "cafe", "mode": "token"}`, "cafeteria and cafe2", nil},
		{"an entry of text alone is a token", `"cafe"`, "cafe cafes", []string{"words/listed @0-4"}},
		{"a token split by a zero-width joiner", `"cafe"`, "ca\u200dfe", []string{"words/listed @0-7"}},
		{"a phrase, whatever separates its words", `{"text": "easy money", "mode": "phrase"}`, "Easy, money now",
			[]string{"words/listed @0-11"}},
		{"a phrase only with nothing but separators between its words",
			`{"text": "easy money", "mode": "phrase"}`, "easy and money", nil},
		{"a phrase only in its order", `{"text": "easy money", "mode": "phrase"}`, "money easy", nil},
		{"a phrase only as whole words", `{"text": "easy money", "mode": "phrase"}`, "easy moneybags", nil},
		{"a prefix starts each of its inflections", `{"text": "lotter", "mode": "prefix"}`,
			"Lottery lotteries lotter", []string{"words/listed @0-7", "words/listed @8-17", "words/listed @18-24"}},
		{"a prefix only at a word's start, and only whole", `{"text": "lotter", "mode": "prefix"}`, "plotter lott",
			nil},
		{"a skeleton spelled as listed", `{"text": "sweeet", "mode": "skeleton"}`, "so sweet here",
			[]string{"words/listed @3-8"}},
		{"a skeleton spelled with fewer repeats", `{"text": "sweeet", "mode": "skeleton"}`, "so swet here",
			[]string{"words/listed @3-7"}},
		{"a skeleton spelled with more repeats, in capitals", `{"text": "sweeet", "mode": "skeleton"}`,
			"so SWEEEET here", []string{"words/listed @3-10"}},
		{"a skeleton with every letter doubled", `{"text": "sweeet", "mode": "skeleton"}`, "so sswweett here",
			[]string{"words/listed @3-11"}},
		{"a skeleton only with its letters", `{"text": "sweet", "mode": "skeleton"}`, "sweat swe sweets", nil},
		{"a skeleton of the folded word: an accented letter repeats its letter",
			`{"text": "ñam", "mode": "skeleton"}`, "NNÑAAM", []string{"words/listed @0-7"}},
		{"an entry's own class, and the detector's for the rest",
			`{"text": "lottery", "class": "scam"}, {"text": "prize", "mode": "prefix"}`, "lottery prizes",
			[]string{"words/scam @0-7", "words/listed @8-14"}},
		{"one word found by several entries, once for each class",
			`{"text": "lottery"}, {"text": "lott", "mode": "prefix"}, {"text": "lotery", "class": "scam",
			"mode": "skeleton"}, {"text": "lottery", "mode": "phrase"}`, "lottery",
			[]string{"words/listed @0-7", "words/scam @0-7"}},
		{"a word in another script, typed either way", `"` + devanagari + `"`, typedWithAVirama + " से",
			[]string{"words/listed @0-18"}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			screen := mustRead(t, wordsScreen(test.entries))
			got := describe(screen.Find(nil, detect.Field{Text: test.text}).Findings)
			if !slices.Equal(got, test.want) {
				t.Errorf("Find(%q) = %v, want %v", test.text, got, test.want)
			}
		})
	}
}
