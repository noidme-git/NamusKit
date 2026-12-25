package fold_test

import (
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/fold"
	"github.com/noidme-git/NamusKit/relay/vectors"
)

// foldInput and foldExpect are a case of the kit's fold vectors: a text, and the kit's fold of it.
type foldInput struct {
	Text string `json:"text"`
}

type foldExpect struct {
	Folded string `json:"folded"`
}

// Fold makes what the kit's fold makes of every case of the kit's fold vectors. The kit has written them, so a run
// without them fails, and a case that disagrees names itself and the OS that made the vectors.
func TestFoldVectors(t *testing.T) {
	vectors.Require(t, "fold").Run(t, func(t *testing.T, c vectors.Case) {
		var input foldInput
		var expect foldExpect
		c.Decode(t, &input, &expect)
		if got := fold.Fold(input.Text).String(); got != expect.Folded {
			t.Errorf("Fold(%+q) = %+q, want %+q", input.Text, got, expect.Folded)
		}
	})
}

// The script steps, after the drops: digits in any script read as 0-9, and in Devanagari a chandrabindu reads as an
// anusvara, as does a nasal with a virama before a consonant, with the kit's fold's own results.
func TestScriptSteps(t *testing.T) {
	tests := []struct {
		name, text, want string
	}{
		{"Gujarati digits", "૧૨", "12"},
		{"Oriya digits", "୩୪", "34"},
		{"Kannada digits", "೫೬", "56"},
		{"Malayalam digits", "൭൮", "78"},
		{"Thai digits", "๑๙", "19"},
		{"a Lao digit", "໒", "2"},
		{"a Tibetan digit", "༣", "3"},
		{"a Myanmar digit", "၄", "4"},
		{"a Khmer digit", "១", "1"},
		{"extended Arabic-Indic digits", "۴۵", "45"},
		{"an N'Ko digit", "߃", "3"},
		{"an Adlam digit", "\U0001e953", "3"},
		{"a Mongolian digit", "᠕", "5"},
		{"digits inside a word", "कोल१२", "कोल12"},
		{"a digit loses an accent", "१\u0301", "1"},
		{"a chandrabindu", "हँसी", "हंसी"},
		{"nga with a virama", "ङ्क", "ंक"},
		{"nya with a virama", "ञ्च", "ंच"},
		{"nna with a virama", "ण्ड", "ंड"},
		{"na with a virama", "हिन्दी", "हिंदी"},
		{"ma with a virama", "म्ब", "ंब"},
		{"two in a word", "सम्बन्ध", "संबंध"},
		{"two in a row", "न्न्द", "ंंद"},
		{"across a joiner the fold leaves out", "न्\u200dद", "ंद"},
		{"across a non-joiner the fold leaves out", "न्\u200cद", "ंद"},
		{"before a consonant with a nukta", "न्ज़", "ंज"},
		{"at the end of a word", "अहम्", "अहम्"},
		{"before a space", "न् द", "न् द"},
		{"before a vowel", "न्अ", "न्अ"},
		{"a consonant that isn't a nasal", "क्क", "क्क"},
		{"nnna, which has its nukta built in", "न\u093c्द", "ऩ्द"},
		{"Bengali keeps its nasal", "ন্দ", "ন্দ"},
		{"Bengali keeps its chandrabindu", "ঁ", "ঁ"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := fold.Fold(test.text).String(); got != test.want {
				t.Errorf("Fold(%+q) = %+q, want %+q", test.text, got, test.want)
			}
		})
	}
}

// Each step of the fold, in order, on cases the vectors don't hold, with the kit's fold's own results, but for the
// difference the package doc chooses: a character beyond the Basic Multilingual Plane and a mark after it, which the
// kit's platform composes as the character of its low 16 bits would, fold as any other pair.
func TestFoldSteps(t *testing.T) {
	tests := []struct {
		name, text, want string
	}{
		{"ASCII is only lowercased", "Gate 42, North!", "gate 42, north!"},
		{"ASCII controls stay", "A\tB\x00", "a\tb\x00"},
		{"empty", "", ""},
		{"an accent on a letter Unicode doesn't compose", "q\u0301", "q"},
		{"every mark on a Latin letter", "a\u0903\u0301\u0302", "a\u0903\u0302"},
		{"a mark at the start stays", "\u0301\u0302", "\u0301"},
		{"after another script's letter, only its first accent goes", "\u0561\u0301\u0302", "\u0561\u0302"},
		{"after a capital that folds out of Latin, the marks stay", "\u0531\u0301", "\u0561\u0301"},
		{"a Cherokee capital folds to its small letter", "\u13a0", "\uab70"},
		{"a Cyrillic letter form stays", "\u1c80", "\u1c80"},
		{"Cyrillic loses its breve", "\u0439", "\u0438"},
		{"Greek with three marks", "\u0390", "\u03b9"},
		{"a Greek capital with a subscript iota", "\u1fbc", "\u03b1"},
		{"a letter that case folds to two", "\u01f0", "j"},
		{"a compatibility form brings back a capital", "\u216b", "xii"},
		{"marks kept after a letter sort by their class", "\u0c15\u0c56\u0c46", "\u0c15\u0c48"},
		{"a vowel sign split by the folding joins again", "\u0c15\u0c48", "\u0c15\u0c48"},
		{"kana keep their voicing mark", "\u30ac", "\u30ac"},
		{"halfwidth kana are full width", "\uff76\uff9e", "\u30ac"},
		{"Hangul jamo join", "\u1112\u1161\u11ab", "\ud55c"},
		{"a skin tone and a joiner leave an emoji sequence", "\U0001f469\U0001f3fd\u200d\U0001f4bb",
			"\U0001f469\U0001f4bb"},
		{"a subdivision flag's tags go", "\U0001f3f4\U000e0067\U000e0062\U000e0065\U000e006e\U000e0067\U000e007f",
			"\U0001f3f4"},
		{"a tag letter and an accent go, not composed as the kit's platform composes a g and an accent",
			"\U000e0067\u0301", ""},
		{"a keycap leaves its digit", "#\ufe0f\u20e3", "#"},
		{"a word joiner and a byte order mark go", "\ufeffword\u2060s", "words"},
		{"a byte that isn't UTF-8 reads as the replacement character", "caf\xe9", "caf\ufffd"},
		{"no joiner added to a long run of marks", "\u05d0" + strings.Repeat("\u0591", 40),
			"\u05d0" + strings.Repeat("\u0591", 40)},
		{"marks of one class keep their order as another class moves before them",
			"\u05d0" + strings.Repeat("\u0591\u05b8\u05a5", 11),
			"\u05d0" + strings.Repeat("\u05b8", 11) + strings.Repeat("\u0591\u05a5", 11)},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := fold.Fold(test.text).String(); got != test.want {
				t.Errorf("Fold(%+q) = %+q, want %+q", test.text, got, test.want)
			}
		})
	}
}

// A folded text says where each part of it came from in the original, in UTF-8 bytes, so a finding in the folded
// text can point at what the person wrote.
func TestSource(t *testing.T) {
	tests := []struct {
		name   string
		text   string
		folded fold.Range
		want   fold.Range
	}{
		{"ASCII maps byte for byte", "North Gate", fold.Range{Start: 6, End: 10}, fold.Range{Start: 6, End: 10}},
		{"an accented letter is its two bytes", "Café au lait", fold.Range{Start: 3, End: 4},
			fold.Range{Start: 3, End: 5}},
		{"what follows an accented letter", "Café au lait", fold.Range{Start: 5, End: 7},
			fold.Range{Start: 6, End: 8}},
		{"a letter typed in two parts is both", "Café!", fold.Range{Start: 3, End: 4},
			fold.Range{Start: 3, End: 6}},
		{"each half of sharp s is the whole letter", "Straße", fold.Range{Start: 4, End: 5},
			fold.Range{Start: 4, End: 6}},
		{"both halves of sharp s", "Straße", fold.Range{Start: 4, End: 6}, fold.Range{Start: 4, End: 6}},
		{"a ligature's letter is the ligature", "ﬁeld", fold.Range{Start: 1, End: 2}, fold.Range{Start: 0, End: 3}},
		{"fullwidth letters", "ＷＩＤＥ", fold.Range{Start: 1, End: 3}, fold.Range{Start: 3, End: 9}},
		{"a dropped skin tone stays with its emoji", "a 👍🏽 b", fold.Range{Start: 2, End: 6},
			fold.Range{Start: 2, End: 6}},
		{"after a dropped skin tone", "a 👍🏽 b", fold.Range{Start: 7, End: 8}, fold.Range{Start: 11, End: 12}},
		{"after a dropped joiner", "rain​fall", fold.Range{Start: 4, End: 8}, fold.Range{Start: 7, End: 11}},
		{"an empty range at the start", "Café", fold.Range{Start: 0, End: 0}, fold.Range{Start: 0, End: 0}},
		{"an empty range at the end", "Café", fold.Range{Start: 4, End: 4}, fold.Range{Start: 5, End: 5}},
		{"a range past the end is clipped", "Café", fold.Range{Start: 2, End: 99}, fold.Range{Start: 2, End: 5}},
		{"a range before the start is clipped", "Café", fold.Range{Start: -3, End: 1}, fold.Range{Start: 0, End: 1}},
		{"a range ending before it starts is empty", "Café", fold.Range{Start: 3, End: 1},
			fold.Range{Start: 3, End: 3}},
		{"an anusvara is the nasal and its virama", "हिन्दी", fold.Range{Start: 6, End: 9},
			fold.Range{Start: 6, End: 12}},
		{"what follows an anusvara", "हिन्दी", fold.Range{Start: 9, End: 12}, fold.Range{Start: 12, End: 15}},
		{"a digit is its digit", "२०२४", fold.Range{Start: 1, End: 3}, fold.Range{Start: 3, End: 9}},
		{"the whole text", "Ｎé", fold.Range{Start: 0, End: 3}, fold.Range{Start: 0, End: 5}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := fold.Fold(test.text).Source(test.folded); got != test.want {
				t.Errorf("Fold(%+q).Source(%v) = %v, want %v", test.text, test.folded, got, test.want)
			}
		})
	}
}

// Folding a folded text again changes it where the kit's own fold does, as the fold's last steps can leave what its
// first steps would change: a character left out after the folding for accents brings a mark first after a letter of
// another script, or two parts of a vowel sign together; a digit or an anusvara the script steps make has marks that
// a Latin letter, or a space, loses; the sort by combining class brings a Latin mark first; and a capital that folds
// to another script keeps the marks its lowercase loses. These are the kit's fold's results, both times.
func TestFoldTwice(t *testing.T) {
	tests := []struct {
		name, text, once, twice string
	}{
		{"a non-joiner before an accent", "\u05d0\u200c\u0301", "\u05d0\u0301", "\u05d0"},
		{"a variation selector before an accent", "\u05d0\ufe0f\u0301", "\u05d0\u0301", "\u05d0"},
		{"a non-joiner between a vowel sign's parts", "\u0b92\u200c\u0bd7", "\u0b92\u0bd7", "\u0b94"},
		{"an anusvara after a Latin letter", "a\u0928\u094d\u0926", "a\u0902\u0926", "a\u0926"},
		{"an anusvara starting a word after a space", " \u0928\u094d\u092f\u093e\u092f",
			" \u0902\u092f\u093e\u092f", " \u092f\u093e\u092f"},
		{"a digit with two accents", "\u0967\u0300\u0301", "1\u0301", "1"},
		{"a joiner the sort brings first", "\u05d0\u05b8\u034f", "\u05d0\u034f\u05b8", "\u05d0\u05b8"},
		{"an Armenian capital", "\u0531\u0301", "\u0561\u0301", "\u0561"},
		{"a Cherokee capital", "\u13a0\u0301", "\uab70\u0301", "\uab70"},
		{"a Cyrillic capital above U+0510", "\u1c89\u0306", "\u1c8a\u0306", "\u1c8a"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			once := fold.Fold(test.text).String()
			if once != test.once {
				t.Fatalf("Fold(%+q) = %+q, want %+q", test.text, once, test.once)
			}
			if twice := fold.Fold(once).String(); twice != test.twice {
				t.Errorf("Fold(%+q) = %+q, want %+q", once, twice, test.twice)
			}
		})
	}
}
