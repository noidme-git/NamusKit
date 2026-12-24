package fold

import (
	"strings"
	"unicode/utf8"
)

// Token is a word or an emoji in a text: where it is, and the key an index matches it by.
type Token struct {
	// Range is where the token is in the text it was read from, in UTF-8 bytes.
	Range Range
	// Key is the token folded to the one form an index holds and a query looks for (see Key). Never empty.
	Key string
}

// Tokens gives the tokens of text, in order, as the kit's search reads them, so an index on a server and one on a
// device hold the same keys.
//
// A word is a run of letters and digits, with the marks and joiners on them, so a word in an Indian script keeps its
// vowel signs and viramas: "नमस्ते" is one word. Invisible formatting inside a word, such as a soft hyphen or a word
// joiner, is part of it. Punctuation, spaces, zero-width spaces and the invisible operators of mathematics separate
// words. Emoji are tokens of their own, so "party🎉" is "party" and "🎉"; ASCII digits, "#" and "*", which start
// keycaps, are read as what they are. Scripts written without spaces between words (Chinese, Japanese, Thai, Lao,
// Khmer and Myanmar) are read a character at a time. A token whose key would be empty, such as a skin tone on its
// own, is left out. A byte that isn't UTF-8 separates words.
//
// Its work grows linearly with the text, whatever the text holds, even one character of thousands of runes.
func Tokens(text string) []Token {
	var w work
	return w.tokens(text)
}

// tokens is Tokens, counting its steps.
func (w *work) tokens(text string) []Token {
	var tokens []Token
	add := func(at Range) {
		if key := w.key(text[at.Start:at.End]); key != "" {
			tokens = append(tokens, Token{Range: at, Key: key})
		}
	}
	wordStart := -1
	endWord := func(at int) {
		if wordStart >= 0 {
			add(Range{Start: wordStart, End: at})
			wordStart = -1
		}
	}
	for at := 0; at < len(text); {
		w.steps++
		end := w.clusterEnd(text, at)
		switch w.roleOf(text[at:end]) {
		case roleWordPart:
			if wordStart < 0 {
				wordStart = at
			}
		case roleStandalone:
			endWord(at)
			add(Range{Start: at, End: end})
		case roleSeparator:
			endWord(at)
		}
		at = end
	}
	endWord(len(text))
	return tokens
}

// Key gives the key a word or an emoji is matched by: the word folded as Fold folds it, without the spaces a
// compatibility form can bring, controls, or ASCII punctuation, so a full-text index's ASCII tokenizer reads it as one
// token. It is empty when nothing in the word is kept.
func Key(word string) string {
	var w work
	return w.key(word)
}

// key is Key, counting its steps.
func (w *work) key(word string) string {
	folded := w.fold(word).String()
	w.steps += len(folded)
	return strings.Map(func(r rune) rune {
		if isKept(r) {
			return r
		}
		return -1
	}, folded)
}

// isKept reports whether a rune of a folded word stays in its key.
func isKept(r rune) bool {
	if r < utf8.RuneSelf {
		return '0' <= r && r <= '9' || 'a' <= r && r <= 'z'
	}
	return propertiesOf(r).class != classSpace
}

// role is what a character is to the tokenizer.
type role int

// The roles.
const (
	// roleSeparator is between tokens: spaces, punctuation, and symbols other than emoji.
	roleSeparator role = iota
	// roleWordPart is part of a word, which runs on through the parts of words after it.
	roleWordPart
	// roleFormatting is invisible formatting, such as a soft hyphen or a word joiner: part of a word it's inside,
	// and nothing outside one.
	roleFormatting
	// roleStandalone is a token on its own: an emoji, or a character of a script written without spaces.
	roleStandalone
)

// roleOf gives a character's role, by its first rune that isn't formatting: a character can start with formatting
// written before what it formats, such as the Arabic number sign before a digit, and is read as what follows.
func (w *work) roleOf(character string) role {
	for _, r := range character {
		w.steps++
		props := propertiesOf(r)
		switch {
		case props.class == classFormat:
			continue
		case r >= utf8.RuneSelf && props.emoji:
			return roleStandalone
		case props.class == classLetter:
			if isWrittenWithoutSpaces(r) {
				return roleStandalone
			}
			return roleWordPart
		case props.class == classDigit, props.class == classWordPart:
			return roleWordPart
		}
		return roleSeparator
	}
	w.steps += len(character)
	if strings.ContainsFunc(character, isSeparatingFormat) {
		return roleSeparator
	}
	return roleFormatting
}

// isSeparatingFormat reports whether r is invisible formatting that separates words: the zero-width space, or an
// invisible operator of mathematics (function application, times, separator and plus).
func isSeparatingFormat(r rune) bool {
	return r == 0x200B || 0x2061 <= r && r <= 0x2064
}

// isWrittenWithoutSpaces reports whether a letter belongs to a script written without spaces between words.
func isWrittenWithoutSpaces(r rune) bool {
	switch {
	case 0x0E00 <= r && r <= 0x0EFF, // Thai and Lao
		0x1000 <= r && r <= 0x109F,   // Myanmar
		0x1780 <= r && r <= 0x17FF,   // Khmer
		0x3005 <= r && r <= 0x3007,   // 々, 〆 and 〇
		0x3040 <= r && r <= 0x30FF,   // Hiragana and Katakana
		0x31F0 <= r && r <= 0x31FF,   // Katakana's small letters for Ainu
		0x3400 <= r && r <= 0x4DBF,   // CJK ideographs, extension A
		0x4E00 <= r && r <= 0x9FFF,   // CJK ideographs
		0xF900 <= r && r <= 0xFAFF,   // CJK compatibility ideographs
		0xFF66 <= r && r <= 0xFF9F,   // halfwidth Katakana
		0x20000 <= r && r <= 0x3FFFF: // CJK ideographs, extensions B and on
		return true
	}
	return false
}
