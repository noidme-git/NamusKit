package fold

// What the fold and the tokens read of a code point, from the generated tables in tables.go. The tables are constant
// strings of fixed-width hex records, searched where they are: no table is built, and nothing is kept between calls.

// class is what a code point is to the fold and the tokens: the general categories they tell apart.
type class uint8

// The classes, as the tables give them.
const (
	// classOther is punctuation, a symbol, or a code point Unicode hasn't assigned.
	classOther class = iota
	// classLetter is a letter of any case or script (Lu, Ll, Lt, Lm, Lo).
	classLetter
	// classDigit is a decimal digit of any script (Nd).
	classDigit
	// classWordPart is another part of a word: a letter number, another number, or private use (Nl, No, Co).
	classWordPart
	// classMark is a mark on the letter before it, spacing or not (Mn, Mc).
	classMark
	// classEnclosingMark is a mark that encloses the character before it, such as the keycap (Me).
	classEnclosingMark
	// classFormat is an invisible format character, such as a joiner or a direction mark (Cf).
	classFormat
	// classSpace is a control character or a space of any width, which a key leaves out (Cc, Zs, Zl, Zp).
	classSpace
)

// breakClass is a code point's Grapheme_Cluster_Break, as far as the segmentation reads it.
type breakClass uint8

// The break classes, as the tables give them. Hangul's syllable classes read as breakOther: they only join letters
// to letters, which a word joins anyway.
const (
	breakOther breakClass = iota
	breakCR
	breakLF
	breakControl
	breakExtend
	breakZWJ
	breakRegionalIndicator
	breakPrepend
	breakSpacingMark
)

// conjunctClass is a code point's Indic_Conjunct_Break: what the rule that keeps an Indic conjunct one character
// reads.
type conjunctClass uint8

// The conjunct classes, as the tables give them.
const (
	conjunctNone conjunctClass = iota
	// conjunctConsonant is a consonant a conjunct joins.
	conjunctConsonant
	// conjunctExtend is a mark or joiner that a conjunct can hold between its consonants.
	conjunctExtend
	// conjunctLinker is a virama that links one consonant to the next.
	conjunctLinker
)

// The properties' bits in a run's record.
const (
	classBits             = 0xF
	breakShift            = 4
	breakBits             = 0xF
	emojiBit              = 1 << 8
	pictographicBit       = 1 << 9
	variationSelectorBit  = 1 << 10
	conjunctShift         = 11
	conjunctBits          = 0x3
	propertyRecord        = 10 // hex digits: the run's first code point (6) and its properties (4)
	caseRangeRecord       = 19 // the first and last code point (6 each), the distance (6) and the step (1)
	caseExpansionRecord   = 24 // the code point and the three it folds to (6 each)
	caseDistanceSignBit   = 0x800000
	caseDistanceRangeSize = 0x1000000
)

// properties is what the tables say of one code point.
type properties struct {
	class  class
	breaks breakClass
	// conjunct is Unicode's Indic_Conjunct_Break.
	conjunct conjunctClass
	// digit is a decimal digit's value, 0 to 9; zero for every other class.
	digit int8
	// emoji is Unicode's Emoji property, pictographic its Extended_Pictographic.
	emoji, pictographic bool
	// variationSelector is Unicode's Variation_Selector property.
	variationSelector bool
}

// propertiesOf gives what the tables say of r. A rune outside Unicode's range reads as unassigned.
func propertiesOf(r rune) properties {
	if r < 0 || r > 0x10FFFF {
		return properties{}
	}
	runs := len(propertyRuns) / propertyRecord
	// The last run that starts at or before r.
	low, high := 0, runs
	for high-low > 1 {
		middle := int(uint(low+high) >> 1)
		if hexAt(propertyRuns, middle*propertyRecord, 6) <= r {
			low = middle
		} else {
			high = middle
		}
	}
	at := low * propertyRecord
	bits := hexAt(propertyRuns, at+6, 4)
	p := properties{
		class:             class(bits & classBits),
		breaks:            breakClass(bits >> breakShift & breakBits),
		conjunct:          conjunctClass(bits >> conjunctShift & conjunctBits),
		emoji:             bits&emojiBit != 0,
		pictographic:      bits&pictographicBit != 0,
		variationSelector: bits&variationSelectorBit != 0,
	}
	if p.class == classDigit {
		// Each run of digits starts at a zero, which the generator checks.
		p.digit = int8((r - hexAt(propertyRuns, at, 6)) % 10)
	}
	return p
}

// caseFolded appends to into what r folds to, and reports whether r folds to anything other than itself. It folds as
// the kit's fold does: Unicode's full case folding, toward lower case where Unicode folds to a capital (Cherokee's
// letters), and leaving the Cyrillic letter forms U+1C80 to U+1C88 as they are.
func caseFolded(r rune, into []rune) ([]rune, bool) {
	if r < 0x80 {
		if 'A' <= r && r <= 'Z' {
			return append(into, r+'a'-'A'), true
		}
		return into, false
	}
	if at, found := findRecord(caseExpansions, caseExpansionRecord, r); found {
		for part := 1; part <= 3; part++ {
			if folded := hexAt(caseExpansions, at+part*6, 6); folded != 0 {
				into = append(into, folded)
			}
		}
		return into, true
	}
	at, found := lastRecordAtOrBefore(caseRanges, caseRangeRecord, r)
	if !found {
		return into, false
	}
	first, last := hexAt(caseRanges, at, 6), hexAt(caseRanges, at+6, 6)
	distance, step := hexAt(caseRanges, at+12, 6), hexAt(caseRanges, at+18, 1)
	if r > last || (r-first)%step != 0 {
		return into, false
	}
	if distance&caseDistanceSignBit != 0 {
		distance -= caseDistanceRangeSize
	}
	return append(into, r+distance), true
}

// findRecord finds the record of a table, of width hex digits each, that starts with r, and gives where it starts.
func findRecord(table string, width int, r rune) (int, bool) {
	at, found := lastRecordAtOrBefore(table, width, r)
	return at, found && hexAt(table, at, 6) == r
}

// lastRecordAtOrBefore finds the last record of a table, of width hex digits each, whose first code point is at or
// before r, and gives where it starts; it reports false when every record starts after r.
func lastRecordAtOrBefore(table string, width int, r rune) (int, bool) {
	low, high := 0, len(table)/width
	for low < high {
		middle := int(uint(low+high) >> 1)
		if hexAt(table, middle*width, 6) <= r {
			low = middle + 1
		} else {
			high = middle
		}
	}
	if low == 0 {
		return 0, false
	}
	return (low - 1) * width, true
}

// hexAt reads the number of digits lowercase hex digits of table at an offset.
func hexAt(table string, at, digits int) rune {
	var value rune
	for index := at; index < at+digits; index++ {
		digit := table[index]
		value <<= 4
		if digit <= '9' {
			value |= rune(digit - '0')
		} else {
			value |= rune(digit-'a') + 10
		}
	}
	return value
}
