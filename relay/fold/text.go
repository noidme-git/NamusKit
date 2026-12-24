package fold

import "sort"

// Range is a part of a text, in UTF-8 bytes: from Start, up to End, which it leaves out.
type Range struct {
	// Start is the offset of the part's first byte.
	Start int
	// End is the offset just after the part's last byte.
	End int
}

// joined gives the least range that holds both r and other.
func (r Range) joined(other Range) Range {
	return Range{Start: min(r.Start, other.Start), End: max(r.End, other.End)}
}

// Text is a text as the fold makes it, which knows where each of its runes came from in the text it was folded from,
// so a finding in the folded text can point at what was written.
type Text struct {
	folded string
	// runes holds, for each rune of folded in order, where it starts in folded and where it came from. It is nil when
	// every byte came from the same byte of the original, as with ASCII text.
	runes []foldedRune
	// length is the original's length in bytes.
	length int
}

// foldedRune is one rune of a folded text: where it starts in the folded text, and the part of the original it came
// from. Runes that one character folds to, such as the two of "ss" from "ß", each came from the whole character.
type foldedRune struct {
	at   int
	from Range
}

// String gives the folded text.
func (t Text) String() string {
	return t.folded
}

// Source gives the part of the original text that a part of the folded text came from: from the start of what the
// part's first rune came from to the end of what its last came from. A range that reaches outside the folded text is
// clipped to it, and an empty one gives the empty range where its place came from.
func (t Text) Source(folded Range) Range {
	start := min(max(folded.Start, 0), len(t.folded))
	end := min(max(folded.End, start), len(t.folded))
	if t.runes == nil {
		return Range{Start: start, End: end}
	}
	first := t.runeAt(start)
	if start == end {
		if first == len(t.runes) {
			return Range{Start: t.length, End: t.length}
		}
		at := t.runes[first].from.Start
		return Range{Start: at, End: at}
	}
	source := t.runes[first].from
	for index := first + 1; index < len(t.runes) && t.runes[index].at < end; index++ {
		source = source.joined(t.runes[index].from)
	}
	return source
}

// runeAt gives the index of the rune holding a byte of the folded text, or the number of runes at its end.
func (t Text) runeAt(offset int) int {
	if offset >= len(t.folded) {
		return len(t.runes)
	}
	return sort.Search(len(t.runes), func(index int) bool { return t.runes[index].at > offset }) - 1
}
