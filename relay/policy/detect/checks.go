package detect

import "strings"

// What the format allows of names, numbers and strings.
const (
	defaultMaxLength   = 20_000
	defaultMaxFindings = 100
	checksumLuhn       = "luhn"
	checksumVerhoeff   = "verhoeff"
	modeToken          = "token"
	modePhrase         = "phrase"
	modePrefix         = "prefix"
	modeSkeleton       = "skeleton"
	longestName        = 64
	longestScheme      = 32
	longestPrefix      = 8
)

// wordModes gives the ways a listed word may match.
func wordModes() []string {
	return []string{modeToken, modePhrase, modePrefix, modeSkeleton}
}

func inRange(number, low, high int) bool {
	return low <= number && number <= high
}

// check checks every value of a document that was read, as the kit does once it has read one: the limits, the lists
// in their names' order, then the detectors in theirs, refusing the first value the format doesn't allow.
func check(doc document) (*Screen, *DocumentError) {
	if !inRange(doc.maxLength, 1, 1_000_000) {
		return nil, refuse("/limits/maxLength", OutOfRange)
	}
	if !inRange(doc.maxFindings, 1, 10_000) {
		return nil, refuse("/limits/maxFindings", OutOfRange)
	}
	c := checker{lists: map[string][]foldedEntry{}, ids: map[string]bool{}}
	for _, l := range doc.lists {
		path := appendKey("/lists", l.name)
		if !isName(l.name) {
			return nil, refuse(path, InvalidName)
		}
		entries := make([]foldedEntry, 0, len(l.entries))
		for _, e := range l.entries {
			folded := foldEntry(e)
			if len(folded.words) == 0 {
				return nil, refuse(folded.textPath(), InvalidValue)
			}
			if e.hasClass && !isName(e.class) {
				return nil, refuse(e.path+"/class", InvalidName)
			}
			entries = append(entries, folded)
		}
		c.lists[l.name] = entries
	}
	screen := &Screen{maxLength: doc.maxLength, maxFindings: doc.maxFindings}
	for _, d := range doc.detectors {
		m, refusal := c.detector(d)
		if refusal != nil {
			return nil, refusal
		}
		screen.detectors = append(screen.detectors, detector{id: d.id, matcher: m})
	}
	return screen, nil
}

// checker checks each detector's values, and the entries of the lists it reads, at their paths, and makes it ready.
type checker struct {
	lists map[string][]foldedEntry
	ids   map[string]bool
}

// detector checks a detector and makes its matcher.
func (c *checker) detector(d detectorSettings) (matcher, *DocumentError) {
	if !isName(d.id) {
		return nil, refuse(d.path+"/id", InvalidName)
	}
	if c.ids[d.id] {
		return nil, refuse(d.path+"/id", RepeatedID)
	}
	c.ids[d.id] = true
	if !isName(d.class) {
		return nil, refuse(d.path+"/class", InvalidName)
	}
	switch d.detectorType {
	case typeDigits:
		return c.digits(d)
	case typeCheckedNumber:
		if !inRange(d.length, 2, 64) {
			return nil, refuse(d.path+"/length", OutOfRange)
		}
		if !inRange(d.maxGap, 0, 16) {
			return nil, refuse(d.path+"/maxGap", OutOfRange)
		}
		return checkedNumberMatcher{
			reader: digitRunReader{maxGap: d.maxGap}, length: d.length, checksum: d.checksum, class: d.class,
		}, nil
	case typeLinks:
		return c.links(d)
	case typeEmail:
		spelledForms, refusal := c.phrases(d.spelledForms, d.class, d.path+"/spelledForms")
		if refusal != nil {
			return nil, refusal
		}
		return emailMatcher{spelledForms: spelledForms, class: d.class}, nil
	case typeWords:
		return c.words(d)
	case typeReservedNames:
		names, refusal := c.phrases(d.lists, d.class, d.path+"/lists")
		if refusal != nil {
			return nil, refusal
		}
		return names, nil
	}
	return nil, refuse(d.path+"/type", UnknownDetectorType)
}

func (c *checker) digits(d detectorSettings) (matcher, *DocumentError) {
	if !inRange(d.minRun, 1, 64) {
		return nil, refuse(d.path+"/minRun", OutOfRange)
	}
	if !inRange(d.maxGap, 0, 16) {
		return nil, refuse(d.path+"/maxGap", OutOfRange)
	}
	reader := digitRunReader{maxGap: d.maxGap}
	var refusal *DocumentError
	if reader.numberWords, refusal = c.values(d.numberWords, 0, 9, d.path+"/numberWords"); refusal != nil {
		return nil, refusal
	}
	if reader.multipliers, refusal = c.values(d.multipliers, 2, 9, d.path+"/multipliers"); refusal != nil {
		return nil, refusal
	}
	var prefixes [][]int
	for index, prefix := range d.prefixes {
		digits, ok := prefixDigits(prefix)
		if !ok {
			return nil, refuse(appendIndex(d.path+"/prefixes", index), InvalidValue)
		}
		prefixes = append(prefixes, digits)
	}
	for index, digit := range d.leading {
		if !inRange(digit, 0, 9) {
			return nil, refuse(appendIndex(d.path+"/leading", index), OutOfRange)
		}
	}
	return digitsMatcher{
		reader: reader, minRun: d.minRun, prefixes: prefixes, leading: d.leading, class: d.class,
	}, nil
}

func (c *checker) links(d detectorSettings) (matcher, *DocumentError) {
	m := linksMatcher{schemes: map[string]bool{}, allowedHosts: newHostSet(), class: d.class}
	for index, scheme := range d.schemes {
		if !isScheme(scheme) {
			return nil, refuse(appendIndex(d.path+"/schemes", index), InvalidValue)
		}
		m.schemes[strings.ToLower(scheme)] = true
	}
	var refusal *DocumentError
	if m.tlds, refusal = c.hosts(d.tlds, d.path+"/tlds"); refusal != nil {
		return nil, refusal
	}
	if m.spelledForms, refusal = c.phrases(d.spelledForms, d.class, d.path+"/spelledForms"); refusal != nil {
		return nil, refusal
	}
	if m.hosts, refusal = c.hosts(d.hosts, d.path+"/hosts"); refusal != nil {
		return nil, refusal
	}
	for index, host := range d.allowedHosts {
		labels, ok := hostLabels(host)
		if !ok {
			return nil, refuse(appendIndex(d.path+"/allowedHosts", index), InvalidValue)
		}
		m.allowedHosts.insert(labels)
	}
	return m, nil
}

// words checks a words detector's entries, each a word or a phrase of words with a class and a mode, and makes its
// matcher: an entry's finding carries its own class, or the detector's.
func (c *checker) words(d detectorSettings) (matcher, *DocumentError) {
	entries, refusal := c.entries(d.lists, d.path+"/lists")
	if refusal != nil {
		return nil, refusal
	}
	m := newWordsMatcher()
	for _, e := range entries {
		if refusal := e.checkWord(); refusal != nil {
			return nil, refusal
		}
		if e.mode != modePhrase {
			if _, refusal := e.oneWord(); refusal != nil {
				return nil, refusal
			}
		}
		class := d.class
		if e.hasClass {
			class = e.class
		}
		m.add(e, class)
	}
	return m, nil
}

// values gives the number words or multipliers of the lists names, each one word with a value from low to high; a
// word listed again keeps its first value.
func (c *checker) values(names []string, low, high int, path string) (map[string]int, *DocumentError) {
	entries, refusal := c.entries(names, path)
	if refusal != nil {
		return nil, refusal
	}
	values := map[string]int{}
	for _, e := range entries {
		if refusal := e.checkValue(low, high); refusal != nil {
			return nil, refusal
		}
		word, refusal := e.oneWord()
		if refusal != nil {
			return nil, refusal
		}
		if _, listed := values[word]; !listed {
			values[word] = e.value
		}
	}
	return values, nil
}

// hosts gives the hosts of the lists names, each entry its text alone and a host.
func (c *checker) hosts(names []string, path string) (hostSet, *DocumentError) {
	hosts := newHostSet()
	entries, refusal := c.entries(names, path)
	if refusal != nil {
		return hostSet{}, refusal
	}
	for _, e := range entries {
		if refusal := e.checkAlone(); refusal != nil {
			return hostSet{}, refusal
		}
		labels, ok := hostLabels(e.text)
		if !ok {
			return hostSet{}, refuse(e.textPath(), InvalidValue)
		}
		hosts.insert(labels)
	}
	return hosts, nil
}

// phrases gives the entries of the lists names as phrases found as class, each entry its text alone.
func (c *checker) phrases(names []string, class, path string) (phrases, *DocumentError) {
	p := phrases{}
	entries, refusal := c.entries(names, path)
	if refusal != nil {
		return nil, refusal
	}
	for _, e := range entries {
		if refusal := e.checkAlone(); refusal != nil {
			return nil, refusal
		}
		p.add(e.words, class)
	}
	return p, nil
}

// entries gives the entries of the lists names, refusing a name no list has before any entry is checked.
func (c *checker) entries(names []string, path string) ([]foldedEntry, *DocumentError) {
	var entries []foldedEntry
	for index, name := range names {
		l, ok := c.lists[name]
		if !ok {
			return nil, refuse(appendIndex(path, index), UnknownList)
		}
		entries = append(entries, l...)
	}
	return entries, nil
}

// foldedEntry is a list's entry with its text read as a text is: its folded words, and the folded characters of its
// first word, which a prefix's length and a skeleton are made of.
type foldedEntry struct {
	entry
	words      []string
	characters []string
}

// foldEntry reads an entry's text.
func foldEntry(e entry) foldedEntry {
	t := readText(e.text, len(e.text))
	folded := foldedEntry{entry: e}
	for index := range t.wordCount() {
		w := t.word(index)
		folded.words = append(folded.words, w.text)
		for position := w.start; index == 0 && position < w.end; position++ {
			folded.characters = append(folded.characters, t.character(position))
		}
	}
	return folded
}

// textPath is where the entry's text is: the entry itself when it's its text alone.
func (e foldedEntry) textPath() string {
	if !e.hasValue && !e.hasClass && !e.hasMode {
		return e.path
	}
	return e.path + "/text"
}

// checkAlone refuses a value, a class or a mode: the entry of a host, a TLD or a phrase is its text alone.
func (e foldedEntry) checkAlone() *DocumentError {
	switch {
	case e.hasValue:
		return refuse(e.path+"/value", UnexpectedKey)
	case e.hasClass:
		return refuse(e.path+"/class", UnexpectedKey)
	case e.hasMode:
		return refuse(e.path+"/mode", UnexpectedKey)
	}
	return nil
}

// checkValue requires a value from low to high, and refuses a class or a mode: a number word's or a multiplier's.
func (e foldedEntry) checkValue(low, high int) *DocumentError {
	switch {
	case !e.hasValue:
		return refuse(e.path+"/value", MissingKey)
	case !inRange(e.value, low, high):
		return refuse(e.path+"/value", OutOfRange)
	case e.hasClass:
		return refuse(e.path+"/class", UnexpectedKey)
	case e.hasMode:
		return refuse(e.path+"/mode", UnexpectedKey)
	}
	return nil
}

// checkWord refuses a value: a listed word may have a class and a mode.
func (e foldedEntry) checkWord() *DocumentError {
	if e.hasValue {
		return refuse(e.path+"/value", UnexpectedKey)
	}
	return nil
}

// oneWord gives the entry's one word, refusing an entry of several.
func (e foldedEntry) oneWord() (string, *DocumentError) {
	if len(e.words) != 1 {
		return "", refuse(e.textPath(), InvalidValue)
	}
	return e.words[0], nil
}

// isName reports whether name is lowercase ASCII letters and digits in words joined by single "." or "-", at most 64
// bytes.
func isName(name string) bool {
	if len(name) < 1 || len(name) > longestName {
		return false
	}
	afterJoiner := true
	for index := 0; index < len(name); index++ {
		switch c := name[index]; {
		case '0' <= c && c <= '9', 'a' <= c && c <= 'z':
			afterJoiner = false
		case (c == '.' || c == '-') && !afterJoiner:
			afterJoiner = true
		default:
			return false
		}
	}
	return !afterJoiner
}

// isScheme reports whether scheme is an ASCII letter, then ASCII letters and digits, at most 32 of them.
func isScheme(scheme string) bool {
	if len(scheme) < 1 || len(scheme) > longestScheme || !isASCIILetter(scheme[0]) {
		return false
	}
	for index := 0; index < len(scheme); index++ {
		if c := scheme[index]; !isASCIILetter(c) && (c < '0' || c > '9') {
			return false
		}
	}
	return true
}

func isASCIILetter(c byte) bool {
	c |= 0x20
	return 'a' <= c && c <= 'z'
}

// prefixDigits gives the digits of prefix when it's 1 to 8 ASCII digits.
func prefixDigits(prefix string) ([]int, bool) {
	if len(prefix) < 1 || len(prefix) > longestPrefix {
		return nil, false
	}
	digits := make([]int, len(prefix))
	for index := 0; index < len(prefix); index++ {
		c := prefix[index]
		if c < '0' || c > '9' {
			return nil, false
		}
		digits[index] = int(c - '0')
	}
	return digits, true
}

// hostLabels gives host's labels, folded, when it's labels of letters, digits and hyphens joined by single dots.
func hostLabels(host string) ([]string, bool) {
	t := readText(host, len(host))
	labels := t.hostLabels(0)
	if len(labels) == 0 || labels[len(labels)-1].end != t.count() {
		return nil, false
	}
	folded := make([]string, len(labels))
	for index, label := range labels {
		folded[index] = t.joined(label.start, label.end)
	}
	return folded, true
}
