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
// words. Detectors read it by index, from left to right, and only through its methods, which count each read as a
// step: so a test bounds the work a text takes as a count, which a busy machine can't move, rather than a time.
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
	// steps is the work done on the text so far: one step for each of its characters folded and each folded
	// character made, one each time a detector reads a folded character, its role, the character it came from or
	// whether a word starts there, one for each folded character of a word whose text it reads, and one for each
	// span it finds.
	steps int
	// cut reports that the text goes on past the characters read.
	cut bool
}

// word is a run of folded characters that aren't separators, and its folded text.
type word struct {
	start, end int
	text       string
}

// readText reads the first limit characters of s, and whether s goes on past them.
func readText(s string, limit int) *text {
	t := &text{}
	read := 0 // the bytes of s read
	for index, piece := range fold.Pieces(s, limit) {
		t.sources = append(t.sources, piece.Source)
		read = piece.Source.End
		for _, character := range piece.Folded {
			t.characters = append(t.characters, character)
			t.roles = append(t.roles, roleOf(character))
			t.pieces = append(t.pieces, index)
		}
	}
	t.cut = read < len(s)
	t.steps = len(t.sources) + len(t.characters)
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

// count is how many folded characters there are.
func (t *text) count() int {
	return len(t.characters)
}

// wordCount is how many words there are.
func (t *text) wordCount() int {
	return len(t.words)
}

// character gives the folded character at index.
func (t *text) character(index int) string {
	t.steps++
	return t.characters[index]
}

// role gives what the folded character at index is: a digit's value, roleLetter or roleSeparator.
func (t *text) role(index int) int8 {
	t.steps++
	return t.roles[index]
}

// piece gives the index of the character of the text that the folded character at index came from.
func (t *text) piece(index int) int {
	t.steps++
	return t.pieces[index]
}

// word gives the word at index, reading its text.
func (t *text) word(index int) word {
	w := t.words[index]
	t.steps += w.end - w.start
	return w
}

// wordStarting gives the word that starts at the folded character at index, reading its text, when one does.
func (t *text) wordStarting(index int) (word, bool) {
	t.steps++
	if at := t.wordAt[index]; at >= 0 {
		return t.word(at), true
	}
	return word{}, false
}

// joined gives the folded characters from start up to end as one string.
func (t *text) joined(start, end int) string {
	t.steps += end - start
	return strings.Join(t.characters[start:end], "")
}

// foundSpans counts the spans a detector found.
func (t *text) foundSpans(count int) {
	t.steps += count
}

// source gives where the folded characters from start up to end came from in the text: from the start of the
// character the first came from to the end of the character the last came from.
func (t *text) source(start, end int) fold.Range {
	return fold.Range{Start: t.sources[t.piece(start)].Start, End: t.sources[t.piece(end-1)].End}
}

// isLabel reports whether the folded character at index may be in a host's label: a letter, a digit or a hyphen.
func (t *text) isLabel(index int) bool {
	return t.role(index) != roleSeparator || t.character(index) == "-"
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
		if position+1 >= t.count() || t.character(position) != "." || !t.isLabel(position+1) {
			break
		}
		position++
	}
	return labels
}

// skeleton gives the word at index's skeleton: its folded characters with each run of one character written once,
// so "sweeet" and "swet" have one skeleton.
func (t *text) skeleton(index int) string {
	w := t.words[index]
	characters := make([]string, 0, w.end-w.start)
	for position := w.start; position < w.end; position++ {
		characters = append(characters, t.character(position))
	}
	return skeleton(characters)
}

// span is a stretch of folded characters, from start up to end, and the class a detector found it as.
type span struct {
	start, end int
	class      string
}
