package instance

import (
	"path"
	"strings"
)

// The longest hostname and label DNS allows (RFC 1035).
const (
	longestHostname = 253
	longestLabel    = 63
)

// isHostname reports whether text is a DNS name of two or more labels, in lower case: each label of letters, digits
// and "-", neither starting nor ending with "-", and the last not all digits (RFC 3696, section 2), so an IPv4
// address isn't one.
func isHostname(text string) bool {
	labels := strings.Split(text, ".")
	if len(text) > longestHostname || len(labels) < 2 || isDigits(labels[len(labels)-1]) {
		return false
	}
	for _, label := range labels {
		if label == "" || len(label) > longestLabel || label[0] == '-' || label[len(label)-1] == '-' {
			return false
		}
		for _, c := range []byte(label) {
			if !(c >= 'a' && c <= 'z' || c >= '0' && c <= '9' || c == '-') {
				return false
			}
		}
	}
	return true
}

// isAbsoluteClean reports whether text is an absolute path, other than the root, written as path.Clean writes it,
// with no control characters.
func isAbsoluteClean(text string) bool {
	return text != "/" && strings.HasPrefix(text, "/") && path.Clean(text) == text && !hasControl(text)
}

// isDigits reports whether text is one or more ASCII digits and nothing else.
func isDigits(text string) bool {
	return text != "" && strings.Trim(text, "0123456789") == ""
}

// hasControl reports whether text holds an ASCII control character.
func hasControl(text string) bool {
	return strings.ContainsFunc(text, func(r rune) bool { return r < ' ' || r == 0x7f })
}
