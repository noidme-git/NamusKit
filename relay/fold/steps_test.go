package fold

import (
	"strings"
	"testing"
	"unicode/utf8"
)

// stepShape is a text made of a part written again and again, after what comes before it once: a sentence repeated,
// or one character that grows with the text, such as a letter with more and more marks.
type stepShape struct {
	name, before, part string
}

// text gives the shape with its part written times times.
func (s stepShape) text(times int) string {
	return s.before + strings.Repeat(s.part, times)
}

// stepShapes gives texts that draw on each step of the fold and the tokens: every script's own steps, each kind of
// character the fold leaves out, and characters the tokens read across many runes.
func stepShapes() []stepShape {
	return []stepShape{
		{name: "ASCII words", part: "Gate 42, North! "},
		{name: "Latin with accents, capitals and compatibility forms",
			part: "Café STRAẞE ＷＩＤＥ ﬁeld Ⅻ e\u0301 "},
		{name: "Devanagari with nasals, a chandrabindu, a nukta and digits",
			part: "हिन्दी सम्बन्ध हँसी ज़रा २०२४ "},
		{name: "vowel signs typed in two parts", part: "\u0b95\u0bc6\u0bbe \u0c15\u0c46\u0c56 \u0995\u09c7\u09be "},
		{name: "emoji with skin tones, joiners, keycaps and flags", part: "👩🏽\u200d💻 #\ufe0f\u20e3 🇮🇳 party🎉 "},
		{name: "invisible formatting", part: "rain\u200bfall soft\u00adhyphen \u200eleft\u200f word\u2060s "},
		{name: "scripts written without spaces", part: "東京タワー ภาษาไทย "},
		{name: "bytes that aren't UTF-8", part: "caf\xe9 \xff\xfe "},
		{name: "a long word", part: "abcé"},
		{name: "a Latin letter's marks", before: "a", part: "\u0301\u0323"},
		{name: "another script's letter with marks of two classes", before: "\u05d0", part: "\u0591\u05b8"},
		{name: "a conjunct of many consonants", part: "क्"},
		{name: "an emoji sequence of many emoji", part: "\U0001f469\u200d"},
		{name: "a run of joiners", before: "a", part: "\u200d"},
	}
}

// Fold and Tokens do work that grows linearly with the text, for every shape of text, including those where one
// character grows with it: eight more blocks of a shape's parts add at most eight times the steps its second block
// added. A block adds at least a step for each of its runes, so the count is of the work done.
func TestStepsGrowLinearly(t *testing.T) {
	calls := []struct {
		name string
		call func(w *work, text string)
	}{
		{"Fold", func(w *work, text string) { w.fold(text) }},
		{"Tokens", func(w *work, text string) { w.tokens(text) }},
	}
	// A block is 120 of a shape's parts: a multiple of 30, as Normalization Form KC's stream-safe form splits a run
	// of marks after every 30, so a run of marks splits in each block as in the others.
	const block = 120
	for _, call := range calls {
		steps := func(text string) int {
			var w work
			call.call(&w, text)
			return w.steps
		}
		for _, shape := range stepShapes() {
			t.Run(call.name+"/"+shape.name, func(t *testing.T) {
				one, two, ten := steps(shape.text(block)), steps(shape.text(2*block)), steps(shape.text(10*block))
				second, lastEight := two-one, ten-two
				if runes := block * utf8.RuneCountInString(shape.part); second < runes {
					t.Errorf("%s's second block of %d runes added %d steps; want at least one a rune", call.name,
						runes, second)
				}
				if lastEight > 8*second {
					t.Errorf("%s's second block added %d steps, and the eight blocks after it %d, %.2f times as many; "+
						"want at most 8", call.name, second, lastEight, float64(lastEight)/float64(second))
				}
			})
		}
	}
}
