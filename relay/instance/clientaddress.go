package instance

import (
	"strings"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// BadHeaderName is a header's name that isn't an HTTP field's name in lower case, or holds a mark the relay can't
// match.
const BadHeaderName strict.Problem = "not a header's name: lower-case letters, digits and !#$%&'*+-.`|~, " +
	"as an HTTP field's name in lower case, with no ^ or _, which the relay can't match"

// checkClientAddressHeader checks the header a module names for its clients' addresses: only the relay and the
// search relay take one, and the search relay needs it; and it's an HTTP field's name (RFC 9110, section 5.1) in
// lower case, the only case the relay reads a header's name in, that the relay can match.
func (m Module) checkClientAddressHeader(c *checker, at string) {
	takes := m.Module.shape()
	at += ".clientAddressHeader"
	switch {
	case m.ClientAddressHeader == "" && takes.needsFront:
		c.refuse(at, Missing)
	case m.ClientAddressHeader == "":
	case !takes.counts:
		c.refuse(at, NotTaken)
	case !config.IsFieldName(m.ClientAddressHeader) || !isMatchedByRelay(m.ClientAddressHeader):
		c.refuse(at, BadHeaderName)
	}
}

// isMatchedByRelay reports whether the relay matches name, an HTTP field's, to the header its front sends: one with no
// upper-case letter, "^" or "_". strfry lower-cases a header's name as it reads a request by setting the 0x20 bit of
// each of its bytes, which leaves lower-case letters, digits and the other marks as they are, but reads "^" as "~" and
// "_" as DEL.
func isMatchedByRelay(name string) bool {
	return !strings.ContainsAny(name, "ABCDEFGHIJKLMNOPQRSTUVWXYZ^_")
}
