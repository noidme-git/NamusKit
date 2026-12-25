package instance

import (
	"io/fs"
	"net/url"
	"path"
	"strings"
)

// The longest plain name, and the longest hostname and label DNS allows (RFC 1035).
const (
	longestName     = 64
	longestHostname = 253
	longestLabel    = 63
)

// isName reports whether text is a plain name: ASCII letters, digits, ".", "_" and "-", starting with a letter or a
// digit, so it can't climb out of a folder it names.
func isName(text string) bool {
	if text == "" || len(text) > longestName || !isAlphanumeric(text[0]) {
		return false
	}
	for _, c := range []byte(text) {
		if !isAlphanumeric(c) && c != '.' && c != '_' && c != '-' {
			return false
		}
	}
	return true
}

// isHostname reports whether text is a DNS name of two or more labels, in lower case: each label of letters, digits
// and "-", neither starting nor ending with "-".
func isHostname(text string) bool {
	labels := strings.Split(text, ".")
	if len(text) > longestHostname || len(labels) < 2 {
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

// isLink reports whether text is a link of scheme to a host, with no user info, which may hold a credential, and no
// query or fragment, an empty one included.
func isLink(text, scheme string) bool {
	link, err := url.Parse(text)
	return err == nil && link.Scheme == scheme && link.Hostname() != "" && link.User == nil &&
		!strings.ContainsAny(text, "?#")
}

// isRelativePath reports whether text is a relative path, with slashes, that stays inside its folder.
func isRelativePath(text string) bool {
	return text != "." && fs.ValidPath(text) && !strings.Contains(text, `\`) && !hasControl(text)
}

// hasControl reports whether text holds an ASCII control character.
func hasControl(text string) bool {
	return strings.ContainsFunc(text, func(r rune) bool { return r < ' ' || r == 0x7f })
}

// isAlphanumeric reports whether a byte is an ASCII letter or digit.
func isAlphanumeric(c byte) bool {
	return c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9'
}
