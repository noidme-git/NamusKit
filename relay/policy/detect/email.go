package detect

import (
	"strings"
	"unicode"
	"unicode/utf8"
)

// emailMatcher finds email addresses: a name, an at sign and a domain, spaces allowed on either side of the at sign,
// and addresses whose at sign is spelled out from lists, standing apart from the name and the domain. A finding covers
// the name to the end of the domain.
type emailMatcher struct {
	spelledForms phrases
	class        string
}

func (m emailMatcher) spans(t *text) []span {
	return append(m.addresses(t), m.spelledOutAddresses(t)...)
}

// addresses gives the addresses with an at sign.
func (m emailMatcher) addresses(t *text) []span {
	var spans []span
	for index := range t.count() {
		if t.character(index) != "@" {
			continue
		}
		nameEnd := index
		for nameEnd > 0 && isWhitespace(t.character(nameEnd-1)) {
			nameEnd--
		}
		domain := index + 1
		for domain < t.count() && isWhitespace(t.character(domain)) {
			domain++
		}
		start, named := nameStart(t, nameEnd)
		end, isDomain := domainEnd(t, domain)
		if named && isDomain {
			spans = append(spans, span{start: start, end: end, class: m.class})
		}
	}
	return spans
}

// spelledOutAddresses gives the addresses whose at sign is the words of a spelled-out form. A spelled-out at sign has
// at least one character between it and the name, and one between it and the domain, so an "at" inside a name isn't
// one. The name and the domain are read only once that character is there, each from the at sign beside it, never
// from an "at" inside them, so the work stays linear.
func (m emailMatcher) spelledOutAddresses(t *text) []span {
	var spans []span
	for index := range t.wordCount() {
		forms := m.spelledForms.matching(t, index)
		if len(forms) == 0 {
			continue
		}
		atSign := forms[0].start
		nameEnd := atSign
		for nameEnd > 0 && isBetween(t, nameEnd-1) {
			nameEnd--
		}
		if nameEnd == atSign {
			continue
		}
		start, named := nameStart(t, nameEnd)
		if !named {
			continue
		}
		for _, form := range forms {
			domain := form.end
			for domain < t.count() && isBetween(t, domain) {
				domain++
			}
			if domain == form.end {
				continue
			}
			if end, isDomain := domainEnd(t, domain); isDomain {
				spans = append(spans, span{start: start, end: end, class: m.class})
			}
		}
	}
	return spans
}

// nameStart gives where the name that ends at nameEnd starts, past any dots it starts with, and whether there's one.
func nameStart(t *text, nameEnd int) (int, bool) {
	start := nameEnd
	for start > 0 && isInName(t, start-1) {
		start--
	}
	for start < nameEnd && t.character(start) == "." {
		start++
	}
	return start, start < nameEnd
}

// domainEnd gives where the domain that starts at index ends, and whether it's one: a host of two labels or more whose
// last label is two letters or more.
func domainEnd(t *text, index int) (int, bool) {
	host := t.hostLabels(index)
	if len(host) < 2 {
		return 0, false
	}
	last := host[len(host)-1]
	if last.end-last.start < 2 {
		return 0, false
	}
	for position := last.start; position < last.end; position++ {
		if t.role(position) != roleLetter {
			return 0, false
		}
	}
	return last.end, true
}

// isInName reports whether the folded character at index may be in an address's name: a letter, a digit, or ".",
// "_", "%", "+" or "-".
func isInName(t *text, index int) bool {
	return t.role(index) != roleSeparator || isOneOf(t.character(index), "._%+-")
}

// isBetween reports whether the folded character at index may sit between a name and a spelled-out at sign, or the at
// sign and the domain: a space, or punctuation or a symbol that can't be in an address.
func isBetween(t *text, index int) bool {
	return t.role(index) == roleSeparator && !isOneOf(t.character(index), "._%+-@")
}

// isOneOf reports whether a folded character is one of the ASCII characters in set.
func isOneOf(character, set string) bool {
	return len(character) == 1 && strings.Contains(set, character)
}

// isWhitespace reports whether a folded character is a space: its first code point is white space.
func isWhitespace(character string) bool {
	r, _ := utf8.DecodeRuneInString(character)
	return unicode.Is(unicode.White_Space, r)
}
