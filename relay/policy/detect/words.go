package detect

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

// phraseMatch is a phrase that matches a text's words from one of them on, and where its last word ends.
type phraseMatch struct {
	phrase
	end int
}

// matching gives the phrases that match t's words from the word at index on.
func (p phrases) matching(t *text, index int) []phraseMatch {
	var matches []phraseMatch
	for _, candidate := range p[t.words[index].text] {
		last := index + len(candidate.rest)
		if last >= len(t.words) {
			continue
		}
		matched := true
		for offset, w := range candidate.rest {
			if t.words[index+1+offset].text != w {
				matched = false
				break
			}
		}
		if matched {
			matches = append(matches, phraseMatch{phrase: candidate, end: t.words[last].end})
		}
	}
	return matches
}

// spans finds each listed phrase where it matches, from its first word to its last; as a reserved names detector
// finds its names.
func (p phrases) spans(t *text) []span {
	var spans []span
	for index, w := range t.words {
		for _, match := range p.matching(t, index) {
			spans = append(spans, span{start: w.start, end: match.end, class: match.class})
		}
	}
	return spans
}
