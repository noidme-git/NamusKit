package fold

import (
	"bytes"
	"cmp"
	"slices"
	"strings"
	"unicode/utf8"

	"golang.org/x/text/unicode/norm"
)

// Fold folds a text as the kit's fold does with no locale: it ignores case, accents and width ("Café" is "cafe",
// "ＨＥＬＬＯ" is "hello", "Straße" is "strasse"), and what keyboards type differently for one word: compatibility
// forms are plain letters ("ﬁ" is "fi"), a vowel sign typed in two parts is the one sign, and invisible formatting,
// variation selectors, skin tones, keycaps and nuktas are left out. Spaces, line breaks and punctuation stay, so the
// folded text splits into words as the text did. A byte that isn't UTF-8 reads as U+FFFD, so the folded text always
// is.
//
// It takes the kit's steps in order. ASCII text is only lowercased. Other text is normalized to Normalization Form
// KC; folded for case and accents; normalized again, as the folding can split a vowel sign in two; and then each
// format character, enclosing mark, variation selector, skin tone and nukta is left out.
//
// The folding for accents is the kit's, which is not Unicode's: a letter keeps its base and loses its marks when the
// base is Latin, Greek or Cyrillic (below U+0510); after a letter of another script only a first mark from those
// scripts goes, and after a capital that folds to another script every mark stays; the marks that stay are sorted by
// their combining class.
func Fold(text string) Text {
	if isASCII(text) {
		return Text{folded: strings.ToLower(text), length: len(text)}
	}
	pieces := decode(text)
	pieces = normalize(pieces)
	pieces = foldCaseAndAccents(pieces)
	pieces = normalize(pieces)
	pieces = dropInvisible(pieces)
	return textOf(pieces, len(text))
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
)

// piece is a rune on its way through the fold, with the part of the original it came from.
type piece struct {
	r    rune
	from Range
}

// isASCII reports whether every byte of text is ASCII.
func isASCII(text string) bool {
	for index := 0; index < len(text); index++ {
		if text[index] >= utf8.RuneSelf {
			return false
		}
	}
	return true
}

// decode reads text's runes, each with its bytes; a byte that isn't UTF-8 is U+FFFD, from that byte alone.
func decode(text string) []piece {
	pieces := make([]piece, 0, len(text))
	for at := 0; at < len(text); {
		r, size := utf8.DecodeRuneInString(text[at:])
		pieces = append(pieces, piece{r: r, from: Range{Start: at, End: at + size}})
		at += size
	}
	return pieces
}

// normalize brings pieces to Normalization Form KC, segment by segment: a segment the form leaves as it is keeps each
// rune's own origin, and the runes of one it changes each came from all of it. The form's stream-safe joiner, which
// it adds after 30 marks in a row, is left out, so the fold adds nothing the text didn't hold.
func normalize(pieces []piece) []piece {
	text := make([]byte, 0, len(pieces))
	starts := make([]int, len(pieces))
	for index, p := range pieces {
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
		first := next
		for next < len(pieces) && starts[next] < end {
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
			from = Range{Start: min(from.Start, p.from.Start), End: max(from.End, p.from.End)}
			if p.r == combiningGraphemeJoiner {
				joiners++
			}
		}
		for len(segment) > 0 {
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
func foldCaseAndAccents(pieces []piece) []piece {
	folded := make([]piece, 0, len(pieces))
	for at := 0; at < len(pieces); {
		end := at + 1
		for end < len(pieces) && propertiesOf(pieces[end].r).breaks == breakExtend {
			end++
		}
		folded = foldCluster(folded, pieces[at], pieces[at+1:end])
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
func foldCluster(folded []piece, base piece, extenders []piece) []piece {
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
		if decomposed := canonicalDecomposition(e.r); len(decomposed) > 0 {
			for _, d := range decomposed {
				folded = append(folded, piece{r: d, from: e.from})
			}
			continue
		}
		folded = append(folded, e)
	}
	slices.SortStableFunc(folded[start:], func(a, b piece) int {
		return cmp.Compare(combiningClass(a.r), combiningClass(b.r))
	})
	return folded
}

// dropInvisible leaves out what the fold doesn't keep of a normalized, folded text: format characters, enclosing
// marks, variation selectors, skin tones and nuktas; and lowercases an ASCII capital a compatibility form brought
// back.
func dropInvisible(pieces []piece) []piece {
	kept := pieces[:0]
	for _, p := range pieces {
		props := propertiesOf(p.r)
		switch {
		case props.class == classFormat, props.class == classEnclosingMark, props.variationSelector,
			skinTonesFirst <= p.r && p.r <= skinTonesLast, isNukta(p.r):
			continue
		case 'A' <= p.r && p.r <= 'Z':
			p.r += 'a' - 'A'
		}
		kept = append(kept, p)
	}
	return kept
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
func textOf(pieces []piece, length int) Text {
	folded := make([]byte, 0, len(pieces))
	runes := make([]foldedRune, len(pieces))
	for index, p := range pieces {
		runes[index] = foldedRune{at: len(folded), from: p.from}
		folded = utf8.AppendRune(folded, p.r)
	}
	return Text{folded: string(folded), runes: runes, length: length}
}
