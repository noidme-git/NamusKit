package instance

import (
	"strings"

	"github.com/noidme-git/NamusKit/relay/strict"
)

// BadHeaderName is a header's name that isn't an HTTP field's name in lower case.
const BadHeaderName strict.Problem = "not a header's name: lower-case letters, digits and !#$%&'*+-.^_`|~, " +
	"as an HTTP field's name in lower case"

// fieldNameMarks are the marks an HTTP field's name may hold beside letters and digits (RFC 9110, section 5.6.2).
const fieldNameMarks = "!#$%&'*+-.^_`|~"

// checkClientAddressHeader checks the header a module names for its clients' addresses: only the relay takes one,
// and it's an HTTP field's name (RFC 9110, section 5.1) in lower case, the only case the relay reads a header's name
// in.
func (m Module) checkClientAddressHeader(c *checker, at string) {
	if m.ClientAddressHeader == "" {
		return
	}
	at += ".clientAddressHeader"
	switch {
	case m.Module != Relay:
		c.refuse(at, NotTaken)
	case !isLowerCaseFieldName(m.ClientAddressHeader):
		c.refuse(at, BadHeaderName)
	}
}

// isLowerCaseFieldName reports whether text is an HTTP field's name with no upper-case letter: one or more
// lower-case letters, digits and fieldNameMarks.
func isLowerCaseFieldName(text string) bool {
	for _, c := range []byte(text) {
		if !(c >= 'a' && c <= 'z' || c >= '0' && c <= '9' || strings.IndexByte(fieldNameMarks, c) >= 0) {
			return false
		}
	}
	return text != ""
}
