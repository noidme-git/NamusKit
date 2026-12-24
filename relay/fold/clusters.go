package fold

import "unicode/utf8"

// clusterEnd gives where the character that starts at offset at of text ends: a grapheme cluster as the kit's
// platform reads one, which is Unicode's extended grapheme cluster (UAX #29) but for two rules. The Hangul syllable
// rules are left out, as they join only letters to letters, which a word joins anyway. And the rule that keeps an
// Indic conjunct one character links consonants only by the viramas of the six scripts that first had it (see
// isFirstLinker); it reads the other linkers, such as Myanmar's virama and Khmer's coeng, as marks that a conjunct can
// hold. A byte that isn't UTF-8 is a character of its own.
func (w *work) clusterEnd(text string, at int) int {
	r, size := utf8.DecodeRuneInString(text[at:])
	previous := propertiesOf(r)
	end := at + size
	var joins clusterJoins
	joins.read(r, previous)
	for end < len(text) {
		w.steps++
		r, size := utf8.DecodeRuneInString(text[end:])
		next := propertiesOf(r)
		if !joins.join(previous, next) {
			break
		}
		joins.read(r, next)
		previous = next
		end += size
	}
	return end
}

// clusterJoins is what a cluster's rules for conjuncts, emoji and flags remember of the runes read so far.
type clusterJoins struct {
	// conjunct is whether the runes end with a consonant and the marks and linkers a conjunct holds after it.
	conjunct bool
	// linked is whether those hold a linker, so the next consonant joins them.
	linked bool
	// pictographic is whether the runes end with a pictographic one and the extenders after it.
	pictographic bool
	// pictographicJoiner is whether they end with those and a zero-width joiner.
	pictographicJoiner bool
	// regionalIndicators counts the regional indicators they end with.
	regionalIndicators int
}

// read takes the next rune of the cluster, r, with its properties p, into account.
func (j *clusterJoins) read(r rune, p properties) {
	switch {
	case p.conjunct == conjunctConsonant:
		j.conjunct, j.linked = true, false
	case j.conjunct && p.conjunct == conjunctLinker && isFirstLinker(r):
		j.linked = true
	case j.conjunct && (p.conjunct == conjunctExtend || p.conjunct == conjunctLinker):
	default:
		j.conjunct, j.linked = false, false
	}
	switch {
	case p.pictographic:
		j.pictographic, j.pictographicJoiner = true, false
	case p.breaks == breakExtend && j.pictographic:
	case p.breaks == breakZWJ && j.pictographic:
		j.pictographic, j.pictographicJoiner = false, true
	default:
		j.pictographic, j.pictographicJoiner = false, false
	}
	if p.breaks == breakRegionalIndicator {
		j.regionalIndicators++
	} else {
		j.regionalIndicators = 0
	}
}

// join reports whether next goes on the cluster that previous is the last rune of so far.
func (j *clusterJoins) join(previous, next properties) bool {
	switch {
	case previous.breaks == breakCR && next.breaks == breakLF:
		return true
	case isControl(previous.breaks), isControl(next.breaks):
		return false
	case next.breaks == breakExtend, next.breaks == breakZWJ, next.breaks == breakSpacingMark,
		previous.breaks == breakPrepend:
		return true
	case j.linked && next.conjunct == conjunctConsonant:
		return true
	case previous.breaks == breakZWJ && j.pictographicJoiner && next.pictographic:
		return true
	case previous.breaks == breakRegionalIndicator && next.breaks == breakRegionalIndicator:
		return j.regionalIndicators%2 == 1
	}
	return false
}

// isControl reports whether a rune of break class b stands alone: a control or a line break's part.
func isControl(b breakClass) bool {
	return b == breakCR || b == breakLF || b == breakControl
}

// isFirstLinker reports whether r is the virama of one of the six scripts the conjunct rule first linked (Unicode
// 15.1): Devanagari, Bengali, Gujarati, Oriya, Telugu and Malayalam. The platform links by these alone.
func isFirstLinker(r rune) bool {
	switch r {
	case 0x094D, 0x09CD, 0x0ACD, 0x0B4D, 0x0C4D, 0x0D4D:
		return true
	}
	return false
}
