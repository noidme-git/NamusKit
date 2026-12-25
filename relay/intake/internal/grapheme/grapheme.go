// Package grapheme splits text into extended grapheme clusters, the characters a person sees, by the rules of
// Unicode Standard Annex #29 and the properties of the Unicode Character Database of the version tables.go names: so
// a relay counts text as Swift counts a String's characters, as the kits' limits do. "e" and a combining accent are
// one character, a family emoji joined by zero-width joiners is one, two regional indicators are one flag, and a
// Devanagari conjunct is one.
//
// tables.go is written from the database's files by TestTablesMatchTheDatabase (ucd_test.go), and
// TestBreakTestCases checks every case of the database's own GraphemeBreakTest.txt; see there how to run them. Its
// table is a constant, so the package holds no variable.
//
// Level: atom.
package grapheme

import "iter"

// property is a code point's Grapheme_Cluster_Break value in its low four bits, with flags above them: whether it's
// Extended_Pictographic, and its Indic_Conjunct_Break value.
type property uint8

// The Grapheme_Cluster_Break values.
const (
	other property = iota
	cr
	lf
	control
	extend
	zwj
	regionalIndicator
	prepend
	spacingMark
	hangulL
	hangulV
	hangulT
	hangulLV
	hangulLVT
)

// The flags, and the masks that take a property apart.
const (
	breakMask     property = 0x0f
	pictographic  property = 1 << 4
	incbLinker    property = 1 << 5
	incbConsonant property = 2 << 5
	incbExtend    property = 3 << 5
	incbMask      property = 3 << 5
)

// runSize is how many bytes a record of runs (tables.go) takes: a run's first code point, in three bytes, big-endian,
// and then its property.
const runSize = 4

// Count is how many extended grapheme clusters text holds. A byte that isn't part of UTF-8 is a character of its own,
// as U+FFFD, which Go reads it as.
func Count(text string) int {
	count := 0
	for range Clusters(text) {
		count++
	}
	return count
}

// Clusters yields text's extended grapheme clusters, in order: each a part of text, together all of it.
func Clusters(text string) iter.Seq[string] {
	return func(yield func(string) bool) {
		var b breaker
		start := 0
		for index, r := range text {
			if b.breaksBefore(r) && index > start {
				if !yield(text[start:index]) {
					return
				}
				start = index
			}
		}
		if start < len(text) {
			yield(text[start:])
		}
	}
}

// The states of the rules that look back further than one code point.
const (
	// none: the code points before match nothing the rule looks for.
	none = iota
	// pictured: an Extended_Pictographic, then Extends (GB11).
	pictured
	// joined: those, then a zero-width joiner, which joins the next pictographic (GB11).
	joined
	// consonant: an InCB Consonant, then InCB Extends (GB9c).
	consonant
	// linked: those, with an InCB Linker among them, which links the next consonant (GB9c).
	linked
)

// breaker applies the rules to one code point after another.
type breaker struct {
	started  bool
	previous property // the Grapheme_Cluster_Break value of the code point before
	regional int      // how many regional indicators come in a row, ending with the code point before
	emoji    int      // none, pictured or joined
	conjunct int      // none, consonant or linked
}

// breaksBefore reports whether a cluster starts at r, the next code point, and moves on past it.
func (b *breaker) breaksBefore(r rune) bool {
	p := propertyOf(r)
	current := p & breakMask
	breaks := !b.started || b.breaks(current, p)
	b.started, b.previous = true, current
	if current == regionalIndicator {
		b.regional++
	} else {
		b.regional = 0
	}
	switch {
	case p&pictographic != 0:
		b.emoji = pictured
	case b.emoji == pictured && current == zwj:
		b.emoji = joined
	case b.emoji != pictured || current != extend:
		b.emoji = none
	}
	switch incb := p & incbMask; {
	case incb == incbConsonant:
		b.conjunct = consonant
	case b.conjunct != none && incb == incbLinker:
		b.conjunct = linked
	case b.conjunct == none || incb != incbExtend:
		b.conjunct = none
	}
	return breaks
}

// breaks reports whether the rules break between the code point before and one whose Grapheme_Cluster_Break value
// is current and whose property is p, each rule in the annex's order, the first that applies deciding.
func (b *breaker) breaks(current, p property) bool {
	previous := b.previous
	switch {
	case previous == cr && current == lf: // GB3
		return false
	case previous == control || previous == cr || previous == lf: // GB4
		return true
	case current == control || current == cr || current == lf: // GB5
		return true
	case previous == hangulL && (current == hangulL || current == hangulV || current == hangulLV ||
		current == hangulLVT): // GB6
		return false
	case (previous == hangulLV || previous == hangulV) && (current == hangulV || current == hangulT): // GB7
		return false
	case (previous == hangulLVT || previous == hangulT) && current == hangulT: // GB8
		return false
	case current == extend || current == zwj || current == spacingMark: // GB9, GB9a
		return false
	case previous == prepend: // GB9b
		return false
	case p&incbMask == incbConsonant && b.conjunct == linked: // GB9c
		return false
	case previous == zwj && p&pictographic != 0 && b.emoji == joined: // GB11
		return false
	case previous == regionalIndicator && current == regionalIndicator && b.regional%2 == 1: // GB12, GB13
		return false
	}
	return true // GB999
}

// The Hangul syllables, whose values follow from their code points rather than a table: each 28th, from the first,
// is LV, and the rest are LVT.
const (
	firstSyllable = 0xAC00
	lastSyllable  = 0xD7A3
	syllableTails = 28
)

// propertyOf is r's property: a Hangul syllable's by its code point, and any other's by the run that holds it, the
// last whose first code point is r or before. The runs start at U+0000, so one holds every code point.
func propertyOf(r rune) property {
	if r >= firstSyllable && r <= lastSyllable {
		if (r-firstSyllable)%syllableTails == 0 {
			return hangulLV
		}
		return hangulLVT
	}
	low, high := 1, len(runs)/runSize
	for low < high {
		middle := int(uint(low+high) >> 1)
		if firstOfRun(middle) <= r {
			low = middle + 1
		} else {
			high = middle
		}
	}
	return property(runs[(low-1)*runSize+3])
}

// firstOfRun is the first code point of the run at index in runs.
func firstOfRun(index int) rune {
	at := index * runSize
	return rune(runs[at])<<16 | rune(runs[at+1])<<8 | rune(runs[at+2])
}
