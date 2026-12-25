package fold_test

import (
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/fold"
)

// Pieces folds each character alone, as the kit's text screen reads a text, and splits each folded character from
// the next, each piece knowing where its character is in the text, in UTF-8 bytes.
func TestPiecesFoldEachCharacterAlone(t *testing.T) {
	type piece struct {
		start, end int
		folded     []string
	}
	tests := []struct {
		name  string
		text  string
		limit int
		want  []piece
	}{
		{"ASCII is lowercased, a character at a time", "Ab", 10, []piece{{0, 1, []string{"a"}}, {1, 2, []string{"b"}}}},
		{"a compatibility form folds to several characters", "ﬁ", 10, []piece{{0, 3, []string{"f", "i"}}}},
		{"a fullwidth digit is its ASCII digit", "５", 10, []piece{{0, 3, []string{"5"}}}},
		{"a keycap is its digit alone", "5\ufe0f\u20e3", 10, []piece{{0, 7, []string{"5"}}}},
		{"a zero-width joiner is part of the character before it, and folds to nothing", "a\u200d", 10,
			[]piece{{0, 4, []string{"a"}}}},
		{"a zero-width space folds to nothing", "1\u200b2", 10,
			[]piece{{0, 1, []string{"1"}}, {1, 4, nil}, {4, 5, []string{"2"}}}},
		{"a family emoji is one character, folded to three", "👩\u200d👩\u200d👧", 10,
			[]piece{{0, 18, []string{"👩", "👩", "👧"}}}},
		{"a conjunct is one character, its nasal joined", "हिन्दी", 10,
			[]piece{{0, 6, []string{"हि"}}, {6, 18, []string{"ं", "दी"}}}},
		{"a nasal and virama before a consonant in the next character are the nasal's", "न्\u200cद", 10,
			[]piece{{0, 9, []string{"ं"}}, {9, 12, []string{"द"}}}},
		{"a mark that starts a character is folded after the character before it", "\n\u0301a", 10,
			[]piece{{0, 1, []string{"\n"}}, {1, 3, nil}, {3, 4, []string{"a"}}}},
		{"a mark at the start of the text is kept", "\u0301", 10, []piece{{0, 2, []string{"\u0301"}}}},
		{"a Devanagari digit with a sign is one character, not one digit", "१ं", 10,
			[]piece{{0, 6, []string{"1ं"}}}},
		{"only the first characters up to the limit are read", "abc", 2,
			[]piece{{0, 1, []string{"a"}}, {1, 2, []string{"b"}}}},
		{"no limit reads nothing", "abc", 0, nil},
		{"an empty text has no pieces", "", 5, nil},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			var got []piece
			for _, p := range fold.Pieces(test.text, test.limit) {
				got = append(got, piece{p.Source.Start, p.Source.End, p.Folded})
			}
			if !slices.EqualFunc(got, test.want, func(a, b piece) bool {
				return a.start == b.start && a.end == b.end && slices.Equal(a.folded, b.folded)
			}) {
				t.Errorf("Pieces(%+q, %d) = %+v, want %+v", test.text, test.limit, got, test.want)
			}
		})
	}
}

// Digit gives the digit a code point stands for, by Unicode 17.0.0's numeric value, Unihan's included, when that's a
// whole number from 0 to 9.
func TestDigit(t *testing.T) {
	tests := []struct {
		name  string
		r     rune
		want  int
		found bool
	}{
		{"an ASCII digit", '7', 7, true},
		{"a Devanagari digit", '५', 5, true},
		{"a Tamil digit", '௨', 2, true},
		{"a negative circled digit", '❶', 1, true},
		{"a double circled digit", '⓽', 9, true},
		{"a circled digit, which the fold makes its digit anyway", '③', 3, true},
		{"a superscript digit, which the fold makes its digit anyway", '²', 2, true},
		{"a Han numeral", '五', 5, true},
		{"the ideographic zero", '〇', 0, true},
		{"a Han numeral for accounts", '壹', 1, true},
		{"a Roman numeral one", 'Ⅰ', 1, true},
		{"an Ethiopic digit", '፩', 1, true},
		{"ten is no digit", '⑩', 0, false},
		{"a half is no digit", '½', 0, false},
		{"a Tamil ten is no digit", '௰', 0, false},
		{"a letter", 'a', 0, false},
		{"a private use character", 0xE000, 0, false},
		{"beyond Unicode", 0x110000, 0, false},
		{"a negative rune", -1, 0, false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, found := fold.Digit(test.r)
			if got != test.want || found != test.found {
				t.Errorf("Digit(%U) = %d, %v, want %d, %v", test.r, got, found, test.want, test.found)
			}
		})
	}
}

// IsLetterMarkOrNumber tells a letter, a mark or a number of any script (Unicode 17.0.0's general categories L, M and
// N) from the rest: punctuation, symbols, spaces, controls, format characters, private use and unassigned code
// points.
func TestIsLetterMarkOrNumber(t *testing.T) {
	tests := []struct {
		name string
		r    rune
		want bool
	}{
		{"an ASCII letter", 'a', true},
		{"a Devanagari consonant", 'क', true},
		{"a Han ideograph", '山', true},
		{"a combining acute", 0x0301, true},
		{"a spacing vowel sign", 0x0903, true},
		{"the keycap", 0x20E3, true},
		{"an ASCII digit", '4', true},
		{"a letter number", 'Ⅻ', true},
		{"another number", '½', true},
		{"a letter new in Unicode 16.0", 0x10D50, true},
		{"a hyphen", '-', false},
		{"a dot", '.', false},
		{"an at sign", '@', false},
		{"a space", ' ', false},
		{"a no-break space", 0x00A0, false},
		{"an emoji", '🙂', false},
		{"the zero-width joiner", 0x200D, false},
		{"a private use character", 0xE000, false},
		{"a supplementary private use character", 0xF0000, false},
		{"an unassigned code point", 0x0378, false},
		{"a control character", '\n', false},
		{"beyond Unicode", 0x110000, false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := fold.IsLetterMarkOrNumber(test.r); got != test.want {
				t.Errorf("IsLetterMarkOrNumber(%U) = %v, want %v", test.r, got, test.want)
			}
		})
	}
}
