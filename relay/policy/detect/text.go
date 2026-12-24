package detect

import (
	"strings"
	"unicode/utf8"

	"github.com/noidme-git/NamusKit/relay/fold"
)

// A folded character's role is the digit it stands for, 0 to 9, or one of these.
const (
	// roleLetter is part of a word that isn't a digit: a letter, a mark or another number.
	roleLetter int8 = -1
	// roleSeparator is between words: a space, punctuation, a symbol such as an emoji, or a control character.
	roleSeparator int8 = -2
)

// text is a text as a screen's detectors read it, as the format's "Reading the text" says: its characters, each folded
// alone, then read as characters again, each knowing the character of the text it came from, with its role and its
// words. Detectors read it by index, from left to right.
type text struct {
	// characters are the folded characters.
	characters []string
	// roles are what each folded character is: a digit's value, roleLetter or roleSeparator.
	roles []int8
	// pieces gives, for each folded character, the index of the character of the text it came from.
	pieces []int
	// sources gives where each character of the text is, in UTF-8 bytes.
	sources []fold.Range
	// words are the runs of folded characters that aren't separators, in order.
	words []word
	// wordAt gives, for each folded character, the index of the word it starts, or -1.
	wordAt []int
}

// word is a run of folded characters that aren't separators, and its folded text.
type word struct {
	start, end int
	text       string
}

// readText reads the first limit characters of s.
func readText(s string, limit int) *text {
	t := &text{}
	for index, piece := range fold.Pieces(s, limit) {
		t.sources = append(t.sources, piece.Source)
		for _, character := range piece.Folded {
			t.characters = append(t.characters, character)
			t.roles = append(t.roles, roleOf(character))
			t.pieces = append(t.pieces, index)
		}
	}
	t.wordAt = make([]int, len(t.characters))
	start := -1
	for index := 0; index <= len(t.characters); index++ {
		if index < len(t.characters) {
			t.wordAt[index] = -1
			if t.roles[index] != roleSeparator {
				if start < 0 {
					start = index
				}
				continue
			}
		}
		if start >= 0 {
			t.wordAt[start] = len(t.words)
			t.words = append(t.words, word{start: start, end: index, text: strings.Join(t.characters[start:index], "")})
			start = -1
		}
	}
	return t
}

// prefixEnd gives where the first limit characters of s end, in UTF-8 bytes.
func prefixEnd(s string, limit int) int {
	pieces := fold.Pieces(s, limit)
	if len(pieces) == 0 {
		return 0
	}
	return pieces[len(pieces)-1].Source.End
}

// roleOf gives what a folded character is: a digit when it's one code point whose numeric value is a whole number
// from 0 to 9, part of a word when its first code point is a letter, a mark or a number, and a separator otherwise.
func roleOf(character string) int8 {
	r, size := utf8.DecodeRuneInString(character)
	if size == len(character) {
		if digit, ok := fold.Digit(r); ok {
			return int8(digit)
		}
	}
	if fold.IsLetterMarkOrNumber(r) {
		return roleLetter
	}
	return roleSeparator
}

// wordsOf gives the folded words of s, as a list entry's text is read.
func wordsOf(s string) []string {
	var words []string
	for _, w := range readText(s, len(s)).words {
		words = append(words, w.text)
	}
	return words
}

// count is how many folded characters there are.
func (t *text) count() int {
	return len(t.characters)
}

// source gives where the folded characters from start up to end came from in the text: from the start of the
// character the first came from to the end of the character the last came from.
func (t *text) source(start, end int) fold.Range {
	return fold.Range{Start: t.sources[t.pieces[start]].Start, End: t.sources[t.pieces[end-1]].End}
}

// isLabel reports whether the folded character at index may be in a host's label: a letter, a digit or a hyphen.
func (t *text) isLabel(index int) bool {
	return t.roles[index] != roleSeparator || t.characters[index] == "-"
}

// hostLabels gives the labels of the host that starts at index: runs of letters, digits and hyphens, joined by single
// dots, read as far as they go. Each label is the folded characters from its start up to its end.
func (t *text) hostLabels(index int) []span {
	var labels []span
	position := index
	for position < t.count() && t.isLabel(position) {
		start := position
		for position < t.count() && t.isLabel(position) {
			position++
		}
		labels = append(labels, span{start: start, end: position})
		if position+1 >= t.count() || t.characters[position] != "." || !t.isLabel(position+1) {
			break
		}
		position++
	}
	return labels
}

// joined gives the folded characters from start up to end as one string.
func (t *text) joined(start, end int) string {
	return strings.Join(t.characters[start:end], "")
}

// span is a stretch of folded characters, from start up to end, and the class a detector found it as.
type span struct {
	start, end int
	class      string
}
