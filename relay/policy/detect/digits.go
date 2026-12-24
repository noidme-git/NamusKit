package detect

// digitRun is a run of digits a reader found: its digits, and the folded characters from its first unit up to the
// end of its last.
type digitRun struct {
	digits     []int
	start, end int
}

// digitRunReader reads runs of digits from left to right. Its units are digits, number words (a whole word listed
// with its digit) and multipliers (a whole word listed with a count, followed by a digit or a number word, standing
// for that digit repeated); between two units there may be at most maxGap characters of the text that fold to
// separators. A word that isn't a unit, or a wider gap, ends a run.
type digitRunReader struct {
	maxGap      int
	numberWords map[string]int
	multipliers map[string]int
}

// digitGap counts the characters of the text that a gap's separators came from, so a character that folds to several,
// such as a family emoji, counts once.
type digitGap struct {
	count, last int
}

func newDigitGap() digitGap {
	return digitGap{last: -1}
}

func (g *digitGap) add(piece int) {
	if piece != g.last {
		g.count++
		g.last = piece
	}
}

func (r digitRunReader) runs(t *text) []digitRun {
	var runs []digitRun
	var current digitRun
	inRun := false
	gap := newDigitGap()
	end := func() {
		if inRun {
			runs = append(runs, current)
		}
		inRun = false
	}
	add := func(digits []int, start, stop int) {
		if inRun {
			current.digits = append(current.digits, digits...)
			current.end = stop
		} else {
			current = digitRun{digits: append([]int(nil), digits...), start: start, end: stop}
			inRun = true
		}
		gap = newDigitGap()
	}
	for index := 0; index < t.count(); {
		switch role := t.roles[index]; {
		case role >= 0:
			add([]int{int(role)}, index, index+1)
			index++
		case role == roleLetter:
			if digits, stop, ok := r.wordUnit(t, index); ok {
				add(digits, index, stop)
				index = stop
			} else {
				end()
				index++
			}
		default:
			if inRun {
				gap.add(t.pieces[index])
				if gap.count > r.maxGap {
					end()
				}
			}
			index++
		}
	}
	end()
	return runs
}

// wordUnit gives the digits of the number word or the multiplier and its digit that start at index, and where they
// end.
func (r digitRunReader) wordUnit(t *text, index int) ([]int, int, bool) {
	at := t.wordAt[index]
	if at < 0 {
		return nil, 0, false
	}
	w := t.words[at]
	if value, ok := r.numberWords[w.text]; ok {
		return []int{value}, w.end, true
	}
	times, ok := r.multipliers[w.text]
	if !ok {
		return nil, 0, false
	}
	value, stop, ok := r.digitAfter(t, w.end)
	if !ok {
		return nil, 0, false
	}
	digits := make([]int, times)
	for index := range digits {
		digits[index] = value
	}
	return digits, stop, true
}

// digitAfter gives the digit or the number word within maxGap separators of position, and where it ends.
func (r digitRunReader) digitAfter(t *text, position int) (int, int, bool) {
	gap := newDigitGap()
	index := position
	for index < t.count() && t.roles[index] == roleSeparator {
		gap.add(t.pieces[index])
		if gap.count > r.maxGap {
			return 0, 0, false
		}
		index++
	}
	if index >= t.count() {
		return 0, 0, false
	}
	if role := t.roles[index]; role >= 0 {
		return int(role), index + 1, true
	}
	if at := t.wordAt[index]; at >= 0 {
		if value, ok := r.numberWords[t.words[at].text]; ok {
			return value, t.words[at].end, true
		}
	}
	return 0, 0, false
}

// digitsMatcher finds runs of at least minRun digits, or of a prefix and then minRun digits, starting with one of the
// leading digits when any are listed.
type digitsMatcher struct {
	reader   digitRunReader
	minRun   int
	prefixes [][]int
	leading  []int
	class    string
}

func (m digitsMatcher) spans(t *text) []span {
	var spans []span
	for _, run := range m.reader.runs(t) {
		if m.isNumber(run.digits) {
			spans = append(spans, span{start: run.start, end: run.end, class: m.class})
		}
	}
	return spans
}

func (m digitsMatcher) isNumber(digits []int) bool {
	if m.isNumberWithoutPrefix(digits) {
		return true
	}
	for _, prefix := range m.prefixes {
		if startsWith(digits, prefix) && m.isNumberWithoutPrefix(digits[len(prefix):]) {
			return true
		}
	}
	return false
}

func (m digitsMatcher) isNumberWithoutPrefix(digits []int) bool {
	if len(digits) < m.minRun {
		return false
	}
	if len(m.leading) == 0 {
		return true
	}
	for _, digit := range m.leading {
		if digits[0] == digit {
			return true
		}
	}
	return false
}

func startsWith(digits, prefix []int) bool {
	if len(digits) < len(prefix) {
		return false
	}
	for index, digit := range prefix {
		if digits[index] != digit {
			return false
		}
	}
	return true
}

// checkedNumberMatcher finds runs of digits alone, with no number words, of exactly length digits whose check passes.
type checkedNumberMatcher struct {
	reader   digitRunReader
	length   int
	checksum string
	class    string
}

func (m checkedNumberMatcher) spans(t *text) []span {
	var spans []span
	for _, run := range m.reader.runs(t) {
		if len(run.digits) == m.length && passes(m.checksum, run.digits) {
			spans = append(spans, span{start: run.start, end: run.end, class: m.class})
		}
	}
	return spans
}

// passes reports whether digits pass a checksum, their last digit the check digit.
func passes(checksum string, digits []int) bool {
	if checksum == checksumLuhn {
		return passesLuhn(digits)
	}
	return passesVerhoeff(digits)
}

// passesLuhn: from the last digit, every second digit is doubled, less 9 when that passes 9, and the sum is a
// multiple of 10.
func passesLuhn(digits []int) bool {
	sum := 0
	for position := range digits {
		digit := digits[len(digits)-1-position]
		if position%2 == 1 {
			digit *= 2
			if digit > 9 {
				digit -= 9
			}
		}
		sum += digit
	}
	return sum%10 == 0
}

// passesVerhoeff: the check of the dihedral group D5 over all the digits, the last included, is 0. The tables are
// Verhoeff's: the group's multiplication, and the permutation applied i times to the digit i places from the end,
// each row the first applied to the row before it.
func passesVerhoeff(digits []int) bool {
	products := [10][10]int8{
		{0, 1, 2, 3, 4, 5, 6, 7, 8, 9},
		{1, 2, 3, 4, 0, 6, 7, 8, 9, 5},
		{2, 3, 4, 0, 1, 7, 8, 9, 5, 6},
		{3, 4, 0, 1, 2, 8, 9, 5, 6, 7},
		{4, 0, 1, 2, 3, 9, 5, 6, 7, 8},
		{5, 9, 8, 7, 6, 0, 4, 3, 2, 1},
		{6, 5, 9, 8, 7, 1, 0, 4, 3, 2},
		{7, 6, 5, 9, 8, 2, 1, 0, 4, 3},
		{8, 7, 6, 5, 9, 3, 2, 1, 0, 4},
		{9, 8, 7, 6, 5, 4, 3, 2, 1, 0},
	}
	permutations := [8][10]int8{
		{0, 1, 2, 3, 4, 5, 6, 7, 8, 9},
		{1, 5, 7, 6, 2, 8, 3, 0, 9, 4},
		{5, 8, 0, 3, 7, 9, 6, 1, 4, 2},
		{8, 9, 1, 6, 0, 4, 3, 5, 2, 7},
		{9, 4, 5, 3, 1, 2, 6, 8, 7, 0},
		{4, 2, 8, 6, 5, 7, 3, 9, 0, 1},
		{2, 7, 9, 3, 8, 0, 6, 4, 1, 5},
		{7, 0, 4, 6, 9, 1, 3, 2, 5, 8},
	}
	check := int8(0)
	for position := range digits {
		digit := digits[len(digits)-1-position]
		check = products[check][permutations[position%8][digit]]
	}
	return check == 0
}
