package fold

import (
	"bytes"
	"slices"
	"strings"
	"unicode/utf8"

	"golang.org/x/text/unicode/norm"
)

// Fold folds a text as the kit's fold does with no locale: it ignores case, accents and width ("Café" is "cafe",
// "ＨＥＬＬＯ" is "hello", "Straße" is "strasse"), and what keyboards type differently for one word: compatibility
// forms are plain letters ("ﬁ" is "fi"), a vowel sign typed in two parts is the one sign, and invisible formatting,
// variation selectors, skin tones, keycaps and nuktas are left out; digits in any script are 0-9 ("२०२४" is "2024"),
// and in Devanagari a chandrabindu is an anusvara, as is a nasal with a virama before another consonant ("हिन्दी" is
// "हिंदी"). Spaces, line breaks and punctuation stay, so the folded text splits into words as the text did. A byte that
// isn't UTF-8 reads as U+FFFD, so the folded text always is.
//
// It takes the kit's steps in order. ASCII text is only lowercased. Other text is normalized to Normalization Form
// KC; folded for case and accents; normalized again, as the folding can split a vowel sign in two; then each format
// character, enclosing mark, variation selector, skin tone and nukta is left out, and each digit and chandrabindu
// takes its form; and last the nasals with a virama before a consonant are joined.
//
// The folding for accents is the kit's, which is not Unicode's: a letter keeps its base and loses its marks when the
// base is Latin, Greek or Cyrillic (below U+0510); after a letter of another script only a first mark from those
// scripts goes, and after a capital that folds to another script every mark stays; the marks that stay are sorted by
// their combining class.
//
// Fold what was written, not a fold of it: folding a folded text again can change it, as the kit's own fold can, where
// its last steps leave what its first would change, such as an anusvara a joined nasal makes at the start of a word,
// which a second folding leaves out after the space before it. A word written with its own script's signs folds to a
// fold that folds to itself.
//
// Its work grows linearly with the text, whatever the text holds, even a letter with thousands of marks.
func Fold(text string) Text {
	var w work
	return w.fold(text)
}

// fold is Fold, counting its steps.
func (w *work) fold(text string) Text {
	if w.isASCII(text) {
		w.steps += len(text)
		return Text{folded: strings.ToLower(text), length: len(text)}
	}
	pieces := w.decode(text)
	pieces = w.normalize(pieces)
	pieces = w.foldCaseAndAccents(pieces)
	pieces = w.normalize(pieces)
	pieces = w.finalForms(pieces)
	pieces = w.joinNasals(pieces)
	return w.textOf(pieces, len(text))
}

// accentedBelow is where the scripts whose marks the fold leaves out end: Latin, IPA, Greek and Cyrillic come
// before U+0510.
const accentedBelow = 0x0510

// The code points the fold reads by value.
const (
	// combiningGraphemeJoiner is what Normalization Form KC's stream-safe form adds after 30 marks in a row.
	combiningGraphemeJoiner = 0x034F
	skinTonesFirst          = 0x1F3FB
	skinTonesLast           = 0x1F3FF
	chandrabindu            = 0x0901
	anusvara                = 0x0902
	virama                  = 0x094D
	// The Devanagari consonants, from ka to ha.
	consonantsFirst = 0x0915
	consonantsLast  = 0x0939
)

// piece is a rune on its way through the fold, with the part of the original it came from.
type piece struct {
	r    rune
	from Range
}

// isASCII reports whether every byte of text is ASCII.
func (w *work) isASCII(text string) bool {
	for index := 0; index < len(text); index++ {
		w.steps++
		if text[index] >= utf8.RuneSelf {
			return false
		}
	}
	return true
}

// decode reads text's runes, each with its bytes; a byte that isn't UTF-8 is U+FFFD, from that byte alone.
func (w *work) decode(text string) []piece {
	pieces := make([]piece, 0, len(text))
	for at := 0; at < len(text); {
		w.steps++
		r, size := utf8.DecodeRuneInString(text[at:])
		pieces = append(pieces, piece{r: r, from: Range{Start: at, End: at + size}})
		at += size
	}
	return pieces
}

// normalize brings pieces to Normalization Form KC, segment by segment: a segment the form leaves as it is keeps each
// rune's own origin, and the runes of one it changes each came from all of it. The form's stream-safe joiner, which
// it adds after 30 marks in a row, is left out, so the fold adds nothing the text didn't hold.
func (w *work) normalize(pieces []piece) []piece {
	text := make([]byte, 0, len(pieces))
	starts := make([]int, len(pieces))
	for index, p := range pieces {
		w.steps++
		starts[index] = len(text)
		text = utf8.AppendRune(text, p.r)
	}
	normalized := make([]piece, 0, len(pieces))
	var segments norm.Iter
	segments.Init(norm.NFKC, text)
	next := 0
	for !segments.Done() {
		begin := segments.Pos()
		segment := segments.Next()
		end := segments.Pos()
		w.steps += end - begin + len(segment)
		first := next
		for next < len(pieces) && starts[next] < end {
			w.steps++
			next++
		}
		read := pieces[first:next]
		if len(read) > 0 && bytes.Equal(segment, text[begin:end]) {
			normalized = append(normalized, read...)
			continue
		}
		var from Range
		switch {
		case len(read) > 0:
			from = read[0].from
		case first < len(pieces):
			// A decomposition into several segments, such as "ﬁ" into "f" and "i", gives all but its last
			// before the text moves on: they came from the character still being written.
			from = pieces[first].from
		}
		joiners := 0
		for _, p := range read {
			w.steps++
			from = from.joined(p.from)
			if p.r == combiningGraphemeJoiner {
				joiners++
			}
		}
		for len(segment) > 0 {
			w.steps++
			r, size := utf8.DecodeRune(segment)
			segment = segment[size:]
			if r == combiningGraphemeJoiner {
				if joiners == 0 {
					continue
				}
				joiners--
			}
			normalized = append(normalized, piece{r: r, from: from})
		}
	}
	return normalized
}

// foldCaseAndAccents folds pieces for case and accents, a cluster at a time: a rune, and the runes after it that
// extend it (Grapheme_Cluster_Break Extend: marks, joiners that don't join, skin tones).
func (w *work) foldCaseAndAccents(pieces []piece) []piece {
	folded := make([]piece, 0, len(pieces))
	for at := 0; at < len(pieces); {
		w.steps++
		end := at + 1
		for end < len(pieces) && propertiesOf(pieces[end].r).breaks == breakExtend {
			w.steps++
			end++
		}
		folded = w.foldCluster(folded, pieces[at], pieces[at+1:end])
		at = end
	}
	return folded
}

// extenderRule is which of a cluster's extenders the folding for accents keeps.
type extenderRule int

// The rules, by the cluster's first rune.
const (
	// keepNone leaves out every extender: after a Latin, Greek or Cyrillic letter.
	keepNone extenderRule = iota
	// keepAfterFirstAccent leaves out the first extender when it is a Latin, Greek or Cyrillic mark: after a rune of
	// another script.
	keepAfterFirstAccent
	// keepAll keeps every extender: after a capital that case folds to another script.
	keepAll
)

// foldCluster appends a cluster's base and extenders as the kit's folding for case and accents makes them.
func (w *work) foldCluster(folded []piece, base piece, extenders []piece) []piece {
	start := len(folded)
	rule := keepNone
	switch r := base.r; {
	case r < utf8.RuneSelf:
		if 'A' <= r && r <= 'Z' {
			r += 'a' - 'A'
		}
		folded = append(folded, piece{r: r, from: base.from})
	default:
		if decomposed := canonicalDecomposition(r); len(decomposed) > 0 && decomposed[0] < accentedBelow {
			r = decomposed[0]
		}
		cased, changed := caseFolded(r, nil)
		switch {
		case changed:
			if r < accentedBelow {
				cased = slices.DeleteFunc(cased, isMark)
			}
			for _, c := range cased {
				w.steps++
				folded = append(folded, piece{r: c, from: base.from})
			}
			if len(cased) > 0 && cased[0] >= accentedBelow {
				rule = keepAll
			}
		default:
			folded = append(folded, piece{r: r, from: base.from})
			if r >= accentedBelow {
				rule = keepAfterFirstAccent
			}
		}
	}
	switch rule {
	case keepNone:
		extenders = nil
	case keepAfterFirstAccent:
		if len(extenders) > 0 && extenders[0].r < accentedBelow {
			extenders = extenders[1:]
		}
	}
	for _, e := range extenders {
		w.steps++
		if decomposed := canonicalDecomposition(e.r); len(decomposed) > 0 {
			for _, d := range decomposed {
				w.steps++
				folded = append(folded, piece{r: d, from: e.from})
			}
			continue
		}
		folded = append(folded, e)
	}
	w.sortByClass(folded[start:])
	return folded
}

// sortByClass sorts a cluster's runes by their canonical combining class, keeping the order of runes of one class, as
// the kit's fold does. Its work is linear in the cluster, however many marks it holds: a cluster already in order, as
// nearly every one is, is only read, and any other is placed by counting its runes of each class, as the classes are
// the 256 values of a byte.
func (w *work) sortByClass(cluster []piece) {
	inOrder := true
	var previous uint8
	for _, p := range cluster {
		w.steps++
		c := combiningClass(p.r)
		if c < previous {
			inOrder = false
			break
		}
		previous = c
	}
	if inOrder {
		return
	}
	// starts holds the count of each class, then where the next rune of that class goes.
	var starts [256]int
	classes := make([]uint8, len(cluster))
	for index, p := range cluster {
		w.steps++
		classes[index] = combiningClass(p.r)
		starts[classes[index]]++
	}
	at := 0
	for c, count := range starts {
		w.steps++
		starts[c] = at
		at += count
	}
	sorted := make([]piece, len(cluster))
	for index, p := range cluster {
		w.steps++
		sorted[starts[classes[index]]] = p
		starts[classes[index]]++
	}
	copy(cluster, sorted)
}

// finalForms gives each rune of a normalized, folded text the form the fold ends with, leaving out the runes it
// doesn't keep.
func (w *work) finalForms(pieces []piece) []piece {
	kept := pieces[:0]
	for _, p := range pieces {
		w.steps++
		if r, ok := finalForm(p.r); ok {
			kept = append(kept, piece{r: r, from: p.from})
		}
	}
	return kept
}

// finalForm gives the form a rune of a normalized, folded text ends with, or false when the fold leaves it out:
// format characters (joiners, direction marks, a soft hyphen), enclosing marks (keycaps), variation selectors, skin
// tones and nuktas go; an ASCII capital, which a compatibility form can bring back, is lowercased; a digit of any
// script is its ASCII digit; and a Devanagari chandrabindu is an anusvara.
func finalForm(r rune) (rune, bool) {
	props := propertiesOf(r)
	switch {
	case props.class == classFormat, props.class == classEnclosingMark, props.variationSelector,
		skinTonesFirst <= r && r <= skinTonesLast, isNukta(r):
		return 0, false
	case 'A' <= r && r <= 'Z':
		return r + 'a' - 'A', true
	case r < utf8.RuneSelf:
		return r, true
	case props.class == classDigit:
		return '0' + rune(props.digit), true
	case r == chandrabindu:
		return anusvara, true
	}
	return r, true
}

// joinNasals writes each Devanagari nasal that has a virama before another consonant as an anusvara, as Hindi writes
// either way ("हिन्दी" and "हिंदी", "सम्बन्ध" and "संबंध"); the anusvara came from the nasal and its virama.
func (w *work) joinNasals(pieces []piece) []piece {
	joined := pieces[:0]
	for index := 0; index < len(pieces); index++ {
		w.steps++
		p := pieces[index]
		if isNasal(p.r) && index+2 < len(pieces) && pieces[index+1].r == virama &&
			consonantsFirst <= pieces[index+2].r && pieces[index+2].r <= consonantsLast {
			p = piece{r: anusvara, from: p.from.joined(pieces[index+1].from)}
			index++
		}
		joined = append(joined, p)
	}
	return joined
}

// isNasal reports whether r is one of the Devanagari nasals the fold joins: nga, nya, nna, na and ma.
func isNasal(r rune) bool {
	switch r {
	case 0x0919, 0x091E, 0x0923, 0x0928, 0x092E:
		return true
	}
	return false
}

// isNukta reports whether r is the nukta of an Indian script: Devanagari, Bengali, Gurmukhi, Gujarati, Oriya,
// Telugu or Kannada.
func isNukta(r rune) bool {
	switch r {
	case 0x093C, 0x09BC, 0x0A3C, 0x0ABC, 0x0B3C, 0x0C3C, 0x0CBC:
		return true
	}
	return false
}

// isMark reports whether r is a mark: what a case folding's output loses after a Latin, Greek or Cyrillic letter.
func isMark(r rune) bool {
	c := propertiesOf(r).class
	return c == classMark || c == classEnclosingMark
}

// canonicalDecomposition gives r's full canonical decomposition, or nothing when r has none.
func canonicalDecomposition(r rune) []rune {
	var encoded [utf8.UTFMax]byte
	decomposition := norm.NFD.Properties(utf8.AppendRune(encoded[:0], r)).Decomposition()
	if decomposition == nil {
		return nil
	}
	runes := make([]rune, 0, len(decomposition))
	for len(decomposition) > 0 {
		d, size := utf8.DecodeRune(decomposition)
		runes = append(runes, d)
		decomposition = decomposition[size:]
	}
	return runes
}

// combiningClass gives r's canonical combining class.
func combiningClass(r rune) uint8 {
	var encoded [utf8.UTFMax]byte
	return norm.NFD.Properties(utf8.AppendRune(encoded[:0], r)).CCC()
}

// textOf makes a Text of the fold's pieces, from an original of length bytes.
func (w *work) textOf(pieces []piece, length int) Text {
	folded := make([]byte, 0, len(pieces))
	runes := make([]foldedRune, len(pieces))
	for index, p := range pieces {
		w.steps++
		runes[index] = foldedRune{at: len(folded), from: p.from}
		folded = utf8.AppendRune(folded, p.r)
	}
	return Text{folded: string(folded), runes: runes, length: length}
}
