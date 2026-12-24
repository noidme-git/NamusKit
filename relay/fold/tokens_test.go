package fold_test

import (
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/fold"
	"github.com/noidme-git/NamusKit/relay/vectors"
)

// tokensInput and tokensExpect are a case of the kit's tokens vectors: a text, and the tokens the kit reads in it,
// with their ranges in UTF-8 bytes.
type tokensInput struct {
	Text string `json:"text"`
}

type tokensExpect struct {
	Tokens []vectorToken `json:"tokens"`
}

type vectorToken struct {
	Start int    `json:"start"`
	End   int    `json:"end"`
	Key   string `json:"key"`
}

// token makes the token from start up to end with key.
func token(start, end int, key string) fold.Token {
	return fold.Token{Range: fold.Range{Start: start, End: end}, Key: key}
}

// Tokens reads what the kit reads in every case of the kit's tokens vectors. The kit has written them, so a run
// without them fails, and a case that disagrees names itself and the OS that made the vectors.
func TestTokensVectors(t *testing.T) {
	vectors.Require(t, "tokens").Run(t, func(t *testing.T, c vectors.Case) {
		var input tokensInput
		var expect tokensExpect
		c.Decode(t, &input, &expect)
		want := make([]fold.Token, 0, len(expect.Tokens))
		for _, w := range expect.Tokens {
			want = append(want, token(w.Start, w.End, w.Key))
		}
		if got := fold.Tokens(input.Text); !slices.Equal(got, want) {
			t.Errorf("Tokens(%+q) = %v, want %v", input.Text, got, want)
		}
	})
}

// How Tokens reads a text, with the kit's own results.
func TestTokens(t *testing.T) {
	tests := []struct {
		name, text string
		want       []fold.Token
	}{
		{"nothing", "", nil},
		{"only punctuation", "...", nil},
		{"words between punctuation", "a.b,c;d", []fold.Token{token(0, 1, "a"), token(2, 3, "b"), token(4, 5, "c"),
			token(6, 7, "d")}},
		{"a soft hyphen inside a word", "ab\u00adcd ef", []fold.Token{token(0, 6, "abcd"), token(7, 9, "ef")}},
		{"formatting a word ends with", "ab\u00ad ef", []fold.Token{token(0, 4, "ab"), token(5, 7, "ef")}},
		{"formatting before a word", "\u00adab", []fold.Token{token(2, 4, "ab")}},
		{"a word joiner inside a word", "ab\u2060cd", []fold.Token{token(0, 7, "abcd")}},
		{"a zero-width space", "ab\u200bcd", []fold.Token{token(0, 2, "ab"), token(5, 7, "cd")}},
		{"an invisible times", "ab\u2062cd", []fold.Token{token(0, 2, "ab"), token(5, 7, "cd")}},
		{"only joiners", "\u200c\u200dab", []fold.Token{token(6, 8, "ab")}},
		{"a lone zero-width space", "\u200b", nil},
		{"a lone joiner", "\u200d", nil},
		{"an emoji after a word", "party\U0001f389", []fold.Token{token(0, 5, "party"), token(5, 9, "\U0001f389")}},
		{"an emoji sequence", "\U0001f468\u200d\U0001f469\u200d\U0001f467 ok",
			[]fold.Token{token(0, 18, "\U0001f468\U0001f469\U0001f467"), token(19, 21, "ok")}},
		{"a skin tone", "\U0001f44d\U0001f3fd!", []fold.Token{token(0, 8, "\U0001f44d")}},
		{"a skin tone on its own", "a \U0001f3fbb", []fold.Token{token(0, 1, "a"), token(6, 7, "b")}},
		{"a variation selector", "❤\ufe0f❤", []fold.Token{token(0, 6, "❤"), token(6, 9, "❤")}},
		{"flags pair their regional indicators", "\U0001f1ee\U0001f1f3\U0001f1fa",
			[]fold.Token{token(0, 8, "\U0001f1ee\U0001f1f3"), token(8, 12, "\U0001f1fa")}},
		{"a keycap is its digit, and # is punctuation", "1\ufe0f\u20e3 #\ufe0f\u20e3", []fold.Token{token(0, 7, "1")}},
		{"a copyright sign is an emoji", "© 2024", []fold.Token{token(0, 2, "©"), token(3, 7, "2024")}},
		{"Thai, a character at a time", "สวัสดี", []fold.Token{token(0, 3, "ส"),
			token(3, 9, "วั"), token(9, 12, "ส"), token(12, 18, "ดี")}},
		{"ideographs, a character at a time", "東京都", []fold.Token{token(0, 3, "東"),
			token(3, 6, "京"), token(6, 9, "都")}},
		{"Khmer's subscript consonant is a character of its own", "ក្ម",
			[]fold.Token{token(0, 6, "ក្"), token(6, 9, "ម")}},
		{"Myanmar's killed consonant is a character of its own", "က်ခ",
			[]fold.Token{token(0, 6, "က်"), token(6, 9, "ခ")}},
		{"a conjunct holds a consonant written without spaces", "\u1000\u094d\u0915",
			[]fold.Token{token(0, 9, "\u1000\u094d\u0915")}},
		{"a conjunct after a consonant written without spaces", "\u0915\u094d\u1000",
			[]fold.Token{token(0, 9, "\u0915\u094d\u1000")}},
		{"a conjunct of Khmer consonants with a Devanagari virama", "\u1780\u094d\u1780",
			[]fold.Token{token(0, 9, "\u1780\u094d\u1780")}},
		{"a conjunct with a joiner", "\u1000\u094d\u200d\u1000", []fold.Token{token(0, 12, "\u1000\u094d\u1000")}},
		{"a conjunct with a vowel sign before its virama", "\u1000\u0941\u094d\u1000",
			[]fold.Token{token(0, 12, "\u1000\u0941\u094d\u1000")}},
		{"a conjunct with Myanmar's virama beside a Devanagari one", "\u1000\u1039\u094d\u1000",
			[]fold.Token{token(0, 12, "\u1000\u1039\u094d\u1000")}},
		{"Myanmar's virama alone links nothing", "\u1000\u1039\u1000",
			[]fold.Token{token(0, 6, "\u1000\u1039"), token(6, 9, "\u1000")}},
		{"a spacing mark ends a conjunct", "\u1000\u094d\u0903\u1000",
			[]fold.Token{token(0, 9, "\u1000\u094d\u0903"), token(9, 12, "\u1000")}},
		{"a space ends a conjunct", "\u1000\u094d \u1000",
			[]fold.Token{token(0, 6, "\u1000\u094d"), token(7, 10, "\u1000")}},
		{"iteration marks", "々〆", []fold.Token{token(0, 3, "々"), token(3, 6, "〆")}},
		{"halfwidth katakana", "ｦｧ", []fold.Token{token(0, 3, "ヲ"), token(3, 6, "ァ")}},
		{"ideographs beyond the first plane", "\U00020000\U00020001",
			[]fold.Token{token(0, 4, "\U00020000"), token(4, 8, "\U00020001")}},
		{"a prepended letter holds the space after it", "ൎ ab", []fold.Token{token(0, 6, "ൎab")}},
		{"the Arabic number sign before digits", "\u0600١٢", []fold.Token{token(0, 6, "12")}},
		{"a line break", "a\r\nb", []fold.Token{token(0, 1, "a"), token(3, 4, "b")}},
		{"a line separator", "x\u2028y", []fold.Token{token(0, 1, "x"), token(4, 5, "y")}},
		{"a mark starting the text", "\u0301ab", []fold.Token{token(2, 4, "ab")}},
		{"a mark after a space", "x \u0301y", []fold.Token{token(0, 1, "x"), token(4, 5, "y")}},
		{"numbers that aren't digits", "① Ⅷ", []fold.Token{token(0, 3, "1"), token(4, 7, "viii")}},
		{"a fraction keeps its slash", "½", []fold.Token{token(0, 2, "1⁄2")}},
		{"private use", "\ue000\ue001", []fold.Token{token(0, 6, "\ue000\ue001")}},
		{"modifier letters", "ʰʱ", []fold.Token{token(0, 4, "hɦ")}},
		{"width forms and an ideographic space", "ａｂ\u3000ｃ",
			[]fold.Token{token(0, 6, "ab"), token(9, 12, "c")}},
		{"a ligature and the ohm sign", "ﬁx Ω", []fold.Token{token(0, 4, "fix"), token(5, 8, "ω")}},
		{"conjoining jamo", "각", []fold.Token{token(0, 9, "각")}},
		{"Hebrew points", "אַב", []fold.Token{token(0, 6, "אַב")}},
		{"Arabic vowel marks", "اَل", []fold.Token{token(0, 6, "اَل")}},
		{"a nasal and virama before a space", "न् द",
			[]fold.Token{token(0, 6, "न्"), token(7, 10, "द")}},
		{"a nasal and virama inside a word", "हिन्दी",
			[]fold.Token{token(0, 18, "हिंदी")}},
		{"two accents", "ä́", []fold.Token{token(0, 5, "a")}},
		{"a byte that isn't UTF-8 separates words", "ab\xffcd", []fold.Token{token(0, 2, "ab"), token(3, 5, "cd")}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := fold.Tokens(test.text); !slices.Equal(got, test.want) {
				t.Errorf("Tokens(%+q) = %v, want %v", test.text, got, test.want)
			}
		})
	}
}

// Key folds a word as the tokens' keys are folded: never with a space or ASCII punctuation in it.
func TestKey(t *testing.T) {
	tests := []struct {
		name, word, want string
	}{
		{"nothing", "", ""},
		{"ASCII", "Velmo42", "velmo42"},
		{"accents and punctuation", "Café!", "cafe"},
		{"only punctuation", "...", ""},
		{"a hyphen", "x-y", "xy"},
		{"a no-break space", "a\u00a0b", "ab"},
		{"the Ogham space mark", "\u1680x", "x"},
		{"a next-line control", "a\u0085b", "ab"},
		{"a paragraph separator", "a\u2029b", "ab"},
		{"a fraction", "½", "1⁄2"},
		{"Devanagari", "हिन्दी", "हिंदी"},
		{"an emoji with a skin tone", "\U0001f44d\U0001f3fd", "\U0001f44d"},
		{"digits", "२०२४", "2024"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := fold.Key(test.word); got != test.want {
				t.Errorf("Key(%+q) = %+q, want %+q", test.word, got, test.want)
			}
		})
	}
}
