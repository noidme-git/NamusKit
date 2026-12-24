package detect

import (
	"slices"
	"strings"
)

// wordsMatcher finds listed words on a text's folded words, each by its mode: a token or a phrase as whole words, a
// prefix at the start of a word, and a skeleton as a word whose skeleton is its own. Each is found as its entry's
// class.
type wordsMatcher struct {
	// phrases are the tokens and the phrases: a token is a phrase of one word.
	phrases phrases
	// prefixes are the prefixes' classes by their folded text, and prefixLengths their lengths in folded characters,
	// shortest first.
	prefixes      map[string][]string
	prefixLengths []int
	// skeletons are the skeletons' classes by their word's skeleton.
	skeletons map[string][]string
}

func newWordsMatcher() *wordsMatcher {
	return &wordsMatcher{phrases: phrases{}, prefixes: map[string][]string{}, skeletons: map[string][]string{}}
}

// add adds an entry, found as class by its mode. A prefix and a skeleton are one word.
func (m *wordsMatcher) add(e foldedEntry, class string) {
	switch e.mode {
	case modePrefix:
		m.prefixes[e.words[0]] = append(m.prefixes[e.words[0]], class)
		if length := len(e.characters); !slices.Contains(m.prefixLengths, length) {
			m.prefixLengths = append(m.prefixLengths, length)
			slices.Sort(m.prefixLengths)
		}
	case modeSkeleton:
		key := skeleton(e.characters)
		m.skeletons[key] = append(m.skeletons[key], class)
	default:
		m.phrases.add(e.words, class)
	}
}

func (m *wordsMatcher) spans(t *text) []span {
	var spans []span
	for index := range t.wordCount() {
		w := t.word(index)
		var classes []string
		for _, length := range m.prefixLengths {
			if length > w.end-w.start {
				break
			}
			classes = append(classes, m.prefixes[t.joined(w.start, w.start+length)]...)
		}
		if len(m.skeletons) > 0 {
			classes = append(classes, m.skeletons[t.skeleton(index)]...)
		}
		for _, class := range classes {
			spans = append(spans, span{start: w.start, end: w.end, class: class})
		}
		for _, match := range m.phrases.matching(t, index) {
			spans = append(spans, span{start: match.start, end: match.end, class: match.class})
		}
	}
	return spans
}

// skeleton gives a word's folded characters with each run of one character written once: "sweeet" and "swet" have
// the skeleton "swet".
func skeleton(characters []string) string {
	var b strings.Builder
	for index, character := range characters {
		if index == 0 || character != characters[index-1] {
			b.WriteString(character)
		}
	}
	return b.String()
}

// phrase is a listed phrase's words after its first, and the class it's found as.
type phrase struct {
	rest  []string
	class string
}

// phrases are listed phrases, folded, indexed by their first word: each matches whole words of a text, in order,
// with only separators between them.
type phrases map[string][]phrase

// add adds a phrase of words, found as class.
func (p phrases) add(words []string, class string) {
	p[words[0]] = append(p[words[0]], phrase{rest: words[1:], class: class})
}

// phraseMatch is a phrase that matches a text's words from one of them on: where its first word starts and its last
// ends.
type phraseMatch struct {
	phrase
	start, end int
}

// matching gives the phrases that match t's words from the word at index on.
func (p phrases) matching(t *text, index int) []phraseMatch {
	var matches []phraseMatch
	first := t.word(index)
	for _, candidate := range p[first.text] {
		if index+len(candidate.rest) >= t.wordCount() {
			continue
		}
		end, matched := first.end, true
		for offset, rest := range candidate.rest {
			w := t.word(index + 1 + offset)
			if w.text != rest {
				matched = false
				break
			}
			end = w.end
		}
		if matched {
			matches = append(matches, phraseMatch{phrase: candidate, start: first.start, end: end})
		}
	}
	return matches
}

// spans finds each listed phrase where it matches, from its first word to its last; as a reserved names detector
// finds its names.
func (p phrases) spans(t *text) []span {
	var spans []span
	for index := range t.wordCount() {
		for _, match := range p.matching(t, index) {
			spans = append(spans, span{start: match.start, end: match.end, class: match.class})
		}
	}
	return spans
}
