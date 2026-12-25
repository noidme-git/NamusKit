package fold

// digitRecord is how many hex digits each record of digitRuns takes: the first and last code point (6 each) and the
// first one's value (1).
const digitRecord = 13

// Digit gives the digit, 0 to 9, that a code point stands for: its numeric value in Unicode 17.0.0, the values
// Unihan gives Han characters included, when that's a whole number from 0 to 9. So "7", "५" and "௨" are digits, as
// are "❶", "Ⅰ" and "五", which no fold makes a decimal digit, and "²" and "③", which the fold already makes one; "⑩"
// and "½" aren't.
func Digit(r rune) (int, bool) {
	if '0' <= r && r <= '9' {
		return int(r - '0'), true
	}
	if p := propertiesOf(r); p.class == classDigit {
		return int(p.digit), true
	}
	at, found := lastRecordAtOrBefore(digitRuns, digitRecord, r)
	if !found || r > hexAt(digitRuns, at+6, 6) {
		return 0, false
	}
	return int(hexAt(digitRuns, at+12, 1) + r - hexAt(digitRuns, at, 6)), true
}

// IsLetterMarkOrNumber reports whether a code point is a letter, a mark or a number of any script: Unicode 17.0.0's
// general categories L, M and N. Punctuation, symbols such as emoji, spaces, controls, format characters, private
// use and unassigned code points aren't.
func IsLetterMarkOrNumber(r rune) bool {
	switch propertiesOf(r).class {
	case classLetter, classDigit, classMark, classEnclosingMark:
		return true
	case classWordPart:
		// The tables' class holds private use too, which isn't a number.
		return !isPrivateUse(r)
	}
	return false
}

// isPrivateUse reports whether r is in one of Unicode's private use areas, whose ranges are fixed.
func isPrivateUse(r rune) bool {
	return 0xE000 <= r && r <= 0xF8FF || 0xF0000 <= r && r <= 0xFFFFD || 0x100000 <= r && r <= 0x10FFFD
}
