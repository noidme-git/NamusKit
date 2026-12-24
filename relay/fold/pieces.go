package fold

import (
	"slices"
	"unicode/utf8"
)

// Piece is one character of a text folded alone, and where the character is in the text.
type Piece struct {
	// Source is where the character is in the text, in UTF-8 bytes.
	Source Range
	// Folded is the character folded, read as characters in turn: often one, sometimes none, as a zero-width space
	// folds to nothing, and sometimes several, as "ﬁ" folds to "f" and "i".
	Folded []string
}

// Pieces folds the first limit characters of text one character at a time, as the kit's text screen reads a text, so
// what a detector finds among the folded characters points at the characters that were written. A character is what
// Tokens reads as one: a grapheme cluster as the kit's platform segments it, such as a letter with its marks, a
// conjunct, a keycap or a family emoji. A limit of zero or less reads nothing.
//
// Each character is folded as Fold folds a text, but for two places where the fold reads it with the character before
// it: a character that starts with a mark, which only a line break, another control or the start of the text comes
// before, is folded after the character before it, as folding leaves out an accent there that it keeps at the start
// of a text; and a Devanagari nasal and the virama after it, written as an anusvara because a consonant follows in
// the next character, are the nasal's piece. The pieces' folded characters, joined, are Fold's text of what was read.
//
// Its work grows linearly with the characters it reads, however long the rest of text is.
func Pieces(text string, limit int) []Piece {
	var w work
	return w.pieces(text, limit)
}

// pieces is Pieces, counting its steps.
func (w *work) pieces(text string, limit int) []Piece {
	// Each folded rune's from is the index of the character it came from, as the range [index, index+1), so joining
	// a nasal with its virama keeps the nasal's index as the start.
	var folded []piece
	var sources []Range
	previous := ""
	for at := 0; at < len(text) && len(sources) < limit; {
		w.steps++
		end := w.clusterEnd(text, at)
		character := text[at:end]
		owner := Range{Start: len(sources), End: len(sources) + 1}
		sources = append(sources, Range{Start: at, End: end})
		for _, r := range w.foldedAfter(character, previous) {
			w.steps++
			folded = append(folded, piece{r: r, from: owner})
		}
		previous = character
		at = end
	}
	folded = w.joinNasals(folded)
	texts := make([][]byte, len(sources))
	for _, p := range folded {
		w.steps++
		texts[p.from.Start] = utf8.AppendRune(texts[p.from.Start], p.r)
	}
	pieces := make([]Piece, len(sources))
	for index, source := range sources {
		w.steps++
		pieces[index] = Piece{Source: source, Folded: w.characters(string(texts[index]))}
	}
	return pieces
}

// foldedAfter gives a character's runes folded, before nasals are joined, after the character before it, which is
// empty at the start of a text.
func (w *work) foldedAfter(character, previous string) []rune {
	first, _ := utf8.DecodeRuneInString(character)
	if previous == "" || !isMark(first) {
		return w.foldedRunes(character)
	}
	// A character can start with a mark only after a control, so previous is a rune or two.
	context := w.foldedRunes(previous)
	whole := w.foldedRunes(previous + character)
	if len(whole) < len(context) || !slices.Equal(whole[:len(context)], context) {
		return w.foldedRunes(character)
	}
	return whole[len(context):]
}

// foldedRunes gives text's runes folded as Fold folds them, before nasals are joined.
func (w *work) foldedRunes(text string) []rune {
	var runes []rune
	if w.isASCII(text) {
		for index := 0; index < len(text); index++ {
			w.steps++
			r := rune(text[index])
			if 'A' <= r && r <= 'Z' {
				r += 'a' - 'A'
			}
			runes = append(runes, r)
		}
		return runes
	}
	pieces := w.decode(text)
	pieces = w.normalize(pieces)
	pieces = w.foldCaseAndAccents(pieces)
	pieces = w.normalize(pieces)
	for _, p := range w.finalForms(pieces) {
		w.steps++
		runes = append(runes, p.r)
	}
	return runes
}

// characters gives text's characters, as Pieces reads them, or nil when it's empty.
func (w *work) characters(text string) []string {
	var characters []string
	for at := 0; at < len(text); {
		w.steps++
		end := w.clusterEnd(text, at)
		characters = append(characters, text[at:end])
		at = end
	}
	return characters
}
