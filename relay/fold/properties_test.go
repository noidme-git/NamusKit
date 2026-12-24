package fold_test

import (
	"fmt"
	"math/rand/v2"
	"strings"
	"testing"
	"unicode"
	"unicode/utf8"

	"github.com/noidme-git/NamusKit/relay/fold"
)

// The property tests draw texts from seeded generators, so a failure names a seed and a text that make it again.

// propertySeeds gives the generators' seeds; each draws propertyTexts texts.
func propertySeeds() []uint64 {
	return []uint64{1, 2, 3, 0x5EED}
}

const propertyTexts = 2000

// writtenScript is a script as its words are written: the letters a syllable starts with, the signs a keyboard types
// after one, in the order it types them, and the signs that end a syllable.
type writtenScript struct {
	name    string
	letters []string
	signs   []string
	finals  []string
	// linker joins a letter to the next in a conjunct, when the script writes conjuncts.
	linker string
	// joiners are the invisible characters the script writes inside a word, between syllables.
	joiners []string
}

// writtenScripts lists the scripts the written-text generator draws words from, with forms a keyboard or a paste
// gives: capitals, precomposed and decomposed accents, compatibility forms, and vowel signs typed in two parts.
func writtenScripts() []writtenScript {
	return []writtenScript{
		{name: "Latin", letters: []string{"a", "e", "q", "z", "A", "Q", "Z", "\u00e9", "e\u0301", "\u00dc", "\u00f1",
			"\u00e7", "\u00c5", "\u212b", "\u00f8", "\u00df", "\u1e9e", "\u00e6", "\u0153", "\u0130", "\u0131",
			"\u01c5", "\ufb01", "\ufb02", "\u017f", "\uff37", "\uff54"},
			signs: []string{"\u0301", "\u0308", "\u0327", "\u0323"}, joiners: []string{"\u00ad", "\u2060"}},
		{name: "Greek", letters: []string{"\u03b1", "\u03a9", "\u2126", "\u03ac", "\u0390", "\u03c2", "\u03a3",
			"\u03d0"}, signs: []string{"\u0301", "\u0308"}},
		{name: "Cyrillic", letters: []string{"\u0438", "\u0439", "\u0401", "\u0436", "\u0462"},
			signs: []string{"\u0306", "\u0308"}},
		{name: "Cyrillic's later letters", letters: []string{"\u1c89", "\u1c80", "\ua640"}},
		{name: "Armenian", letters: []string{"\u0561", "\u0531", "\u0587", "\ufb13"}},
		{name: "Cherokee", letters: []string{"\u13a0", "\uab70", "\u13f8"}},
		{name: "Hebrew", letters: []string{"\u05d0", "\u05d1", "\u05e9"},
			signs: []string{"\u05bc", "\u05c1", "\u05b8"}},
		{name: "Arabic", letters: []string{"\u0628", "\u0629", "\u0644", "\u0627", "\ufefb"},
			signs: []string{"\u0651", "\u064e", "\u0650"}, joiners: []string{"\u200c"}},
		{name: "Devanagari", letters: []string{"\u0915", "\u0937", "\u0924", "\u0928", "\u092e", "\u0923",
			"\u0919", "\u091e", "\u0939", "\u091c", "\u0921", "\u092b", "\u095b", "\u091c\u093c"},
			signs:  []string{"\u093e", "\u093f", "\u0940", "\u094b", "\u0941", "\u0943", "\u0947"},
			finals: []string{"\u0901", "\u0902", "\u0903"}, linker: "\u094d", joiners: []string{"\u200d", "\u200c"}},
		{name: "Bengali", letters: []string{"\u0995", "\u0996", "\u0997", "\u09a8", "\u09df", "\u09af\u09bc"},
			signs:  []string{"\u09be", "\u09bf", "\u09c1", "\u09cb", "\u09cc", "\u09c7\u09be", "\u09c7\u09d7"},
			finals: []string{"\u0982", "\u0981"}, linker: "\u09cd"},
		{name: "Gurmukhi", letters: []string{"\u0a16", "\u0a15", "\u0a59", "\u0a16\u0a3c"},
			signs: []string{"\u0a4b", "\u0a40"}, linker: "\u0a4d"},
		{name: "Tamil", letters: []string{"\u0b95", "\u0baa", "\u0bae", "\u0bb2"},
			signs: []string{"\u0bca", "\u0bcb", "\u0bcc", "\u0bc6\u0bbe", "\u0bc6\u0bd7", "\u0bc7\u0bbe",
				"\u0bbf"}, linker: "\u0bcd"},
		{name: "Telugu", letters: []string{"\u0c2a", "\u0c2e", "\u0c15"},
			signs: []string{"\u0c48", "\u0c46\u0c56", "\u0c4a"}, finals: []string{"\u0c02"}, linker: "\u0c4d"},
		{name: "Kannada", letters: []string{"\u0c95", "\u0caa", "\u0c95\u0cbc"},
			signs: []string{"\u0ccb", "\u0cc6\u0cc2\u0cd5"}},
		{name: "Malayalam", letters: []string{"\u0d2e", "\u0d15"}, signs: []string{"\u0d4a", "\u0d46\u0d3e"},
			linker: "\u0d4d"},
		{name: "Thai", letters: []string{"\u0e01", "\u0e02", "\u0e04", "\u0e40"},
			signs: []string{"\u0e31", "\u0e33"}, finals: []string{"\u0e48"}},
		{name: "Lao", letters: []string{"\u0e81", "\u0e82"}, signs: []string{"\u0eb3"}},
		{name: "Myanmar", letters: []string{"\u1000", "\u1001"}, signs: []string{"\u103b", "\u102c"},
			finals: []string{"\u103a"}, linker: "\u1039"},
		{name: "Khmer", letters: []string{"\u1780", "\u1781"}, signs: []string{"\u17b6"}, linker: "\u17d2"},
		{name: "ideographs and kana", letters: []string{"\u5c71", "\u6c34", "\u6728", "\u3005", "\u3006", "\u3007",
			"\u30a2", "\uff71", "\u306c", "\u30ac", "\uff76\uff9e", "\u31f0", "\U00020000", "\uf900", "\u337f",
			"\u338f"}},
		{name: "Hangul", letters: []string{"\ud55c", "\u1112\u1161\u11ab", "\u3131", "\uffa1"}},
		{name: "emoji", letters: []string{"\U0001f389", "\U0001f44d", "\U0001f44d\U0001f3fd", "\u2764\ufe0f",
			"\U0001f469\u200d\U0001f4bb", "\U0001f1ee\U0001f1f3", "1\ufe0f\u20e3", "\u00a9", "\u2122", "\u231a",
			"\U0001f3f4\U000e0067\U000e0062\U000e0065\U000e006e\U000e0067\U000e007f", "\U0001fae9"}},
		{name: "digits", letters: []string{"0", "7", "\u0966", "\u096f", "\u09e7", "\u0a67", "\u0be7", "\u0c67",
			"\u0663", "\u06f4", "\u0e53", "\u0f23", "\u1044", "\u17e1", "\U0001d7d1", "\u2460", "\u2474",
			"\u00bd", "\u216b", "\u00b2", "\uff19"}},
	}
}

// writtenSeparators are what the written-text generator puts between words.
func writtenSeparators() []string {
	return []string{" ", " ", " ", ", ", ". ", "! ", "\n", "\r\n", "\t", "\u3000", "\u00a0", "\u200b", "-", "'", "—",
		"…", " «", "» ", "\u200e ", "।", "؟ "}
}

// writtenText draws a text of words, each in one script and written as that script is written.
func writtenText(random *rand.Rand) string {
	scripts := writtenScripts()
	separators := writtenSeparators()
	var text strings.Builder
	for word := range 1 + random.IntN(6) {
		if word > 0 {
			text.WriteString(pick(random, separators))
		}
		script := scripts[random.IntN(len(scripts))]
		for syllable := range 1 + random.IntN(4) {
			if syllable > 0 && len(script.joiners) > 0 && random.IntN(5) == 0 {
				text.WriteString(pick(random, script.joiners))
			}
			text.WriteString(pick(random, script.letters))
			if script.linker != "" && random.IntN(3) == 0 {
				text.WriteString(script.linker)
				if len(script.joiners) > 0 && random.IntN(3) == 0 {
					text.WriteString(pick(random, script.joiners))
				}
				text.WriteString(pick(random, script.letters))
			}
			if len(script.signs) > 0 && random.IntN(2) == 0 {
				text.WriteString(pick(random, script.signs))
			}
			if len(script.finals) > 0 && random.IntN(4) == 0 {
				text.WriteString(pick(random, script.finals))
			}
		}
	}
	return text.String()
}

// anyText draws a text of anything: pieces of written words, marks, joiners and controls in any order, any code
// point, and bytes that aren't UTF-8.
func anyText(random *rand.Rand) string {
	var pieces []string
	for _, script := range writtenScripts() {
		pieces = append(pieces, script.letters...)
		pieces = append(pieces, script.signs...)
		pieces = append(pieces, script.finals...)
		pieces = append(pieces, script.joiners...)
		if script.linker != "" {
			pieces = append(pieces, script.linker)
		}
	}
	pieces = append(pieces, writtenSeparators()...)
	pieces = append(pieces, "\u034f", "\u0901", "\u093c", "\u20dd", "\ufe0e", "\U0001F3FB", "\u2061", "\u0600", "\u0d4e",
		"\U0001F1EE", "\r", "\x00", "\u2028", "\ufffd", "#", "*", "@", "\"")
	var text strings.Builder
	for range 1 + random.IntN(16) {
		switch random.IntN(10) {
		case 0:
			text.WriteRune(rune(random.IntN(utf8.MaxRune + 1)))
		case 1:
			text.WriteByte(byte(0x80 + random.IntN(0x80)))
		default:
			text.WriteString(pick(random, pieces))
		}
	}
	return text.String()
}

// pick draws one of choices.
func pick(random *rand.Rand, choices []string) string {
	return choices[random.IntN(len(choices))]
}

// forEachText runs check on each text a generator draws, for each seed, until one fails.
func forEachText(t *testing.T, draw func(*rand.Rand) string, check func(text string) string) {
	t.Helper()
	for _, seed := range propertySeeds() {
		random := rand.New(rand.NewPCG(seed, seed))
		for range propertyTexts {
			text := draw(random)
			if problem := check(text); problem != "" {
				t.Fatalf("seed %d, text %+q: %s", seed, text, problem)
			}
		}
	}
}

// Folding a word's fold again leaves it as it is, for each word of text written as its scripts are written: each
// letter with the signs its own script writes. Folding a whole text's fold again can change it, as the kit's own fold
// can (see TestFoldTwice).
func TestFoldOfAWordIsIdempotent(t *testing.T) {
	forEachText(t, writtenText, func(text string) string {
		for _, token := range fold.Tokens(text) {
			word := text[token.Range.Start:token.Range.End]
			once := fold.Fold(word).String()
			if twice := fold.Fold(once).String(); twice != once {
				return fmt.Sprintf("the word %+q folds to %+q, which folds to %+q", word, once, twice)
			}
		}
		return ""
	})
}

// A folded text, of any text, is UTF-8 and holds nothing the fold leaves out or changes in its last steps: no
// format character, enclosing mark, variation selector, skin tone, nukta, ASCII capital, digit other than 0-9, or
// chandrabindu. Each part of it came from a part of the text.
func TestFoldOfAnyText(t *testing.T) {
	forEachText(t, anyText, func(text string) string {
		folded := fold.Fold(text)
		s := folded.String()
		if !utf8.ValidString(s) {
			return "folds to text that isn't UTF-8"
		}
		for at, r := range s {
			switch {
			case unicode.In(r, unicode.Cf, unicode.Me, unicode.Variation_Selector), 0x1F3FB <= r && r <= 0x1F3FF,
				r == 0x093C, r == 0x09BC, r == 0x0A3C, r == 0x0ABC, r == 0x0B3C, r == 0x0C3C, r == 0x0CBC, r == 0x0901,
				unicode.IsUpper(r) && r < utf8.RuneSelf, unicode.Is(unicode.Nd, r) && r >= utf8.RuneSelf:
				return fmt.Sprintf("folds to %+q, which holds %U", s, r)
			}
			source := folded.Source(fold.Range{Start: at, End: at + utf8.RuneLen(r)})
			if source.Start < 0 || source.Start > source.End || source.End > len(text) {
				return "a rune of its fold came from outside it"
			}
		}
		return ""
	})
}

// Every token of any text has a key, which holds no space, control or ASCII punctuation and is the key of what the
// token covers; the tokens come in order, inside the text, and don't overlap.
func TestTokensOfAnyText(t *testing.T) {
	for _, draw := range []func(*rand.Rand) string{writtenText, anyText} {
		forEachText(t, draw, func(text string) string {
			end := 0
			for _, token := range fold.Tokens(text) {
				switch {
				case token.Range.Start < end || token.Range.End <= token.Range.Start || token.Range.End > len(text):
					return "a token's range is out of order or outside the text"
				case token.Key == "":
					return "a token has no key"
				case strings.ContainsFunc(token.Key, notInKey):
					return fmt.Sprintf("the key %+q holds a space, a control or ASCII punctuation", token.Key)
				case fold.Key(text[token.Range.Start:token.Range.End]) != token.Key:
					return fmt.Sprintf("the key %+q isn't the key of what its token covers", token.Key)
				}
				end = token.Range.End
			}
			return ""
		})
	}
}

// Keys of written text fold to themselves, so a query typed as a key finds it.
func TestKeysAreTheirOwnKeys(t *testing.T) {
	forEachText(t, writtenText, func(text string) string {
		for _, token := range fold.Tokens(text) {
			if again := fold.Key(token.Key); again != token.Key {
				return fmt.Sprintf("the key %+q has the key %+q", token.Key, again)
			}
		}
		return ""
	})
}

// notInKey reports whether a key may not hold r: a space, a control, or ASCII other than digits and lowercase
// letters.
func notInKey(r rune) bool {
	if r < utf8.RuneSelf {
		return !('0' <= r && r <= '9' || 'a' <= r && r <= 'z')
	}
	return unicode.In(r, unicode.Cc, unicode.Zs, unicode.Zl, unicode.Zp)
}
