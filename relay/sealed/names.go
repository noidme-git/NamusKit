package sealed

import "strings"

// The prefixes of the two kinds of actor.
const (
	staffPrefix  = "staff:"
	modulePrefix = "system:"
)

// isValid reports whether the actor is a member of staff or a module, by a name of the bytes a name may hold, 128
// bytes in all at most.
func (a Actor) isValid() bool {
	name, isStaff := strings.CutPrefix(string(a), staffPrefix)
	if !isStaff {
		var isModule bool
		if name, isModule = strings.CutPrefix(string(a), modulePrefix); !isModule {
			return false
		}
	}
	return name != "" && len(a) <= 128 && isName(name, 128)
}

// isReason reports whether text is a reason a read or a hold may give: 1 to 128 ASCII letters, digits, and - _ . or
// :, naming the case, order or request it's for, such as "case:K7Q2M9XW3A".
func isReason(text string) bool {
	return isName(text, 128)
}

// isName reports whether text is 1 to most ASCII letters, digits, and - _ . or :, so it can name a kind, a case or an
// identity, and can carry no address, sentence or message.
func isName(text string, most int) bool {
	if len(text) == 0 || len(text) > most {
		return false
	}
	for _, c := range []byte(text) {
		isLetter := c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z'
		if !isLetter && (c < '0' || c > '9') && c != '-' && c != '_' && c != '.' && c != ':' {
			return false
		}
	}
	return true
}

// isRef reports whether r is a reference the store makes: 32 lowercase hex digits.
func isRef(r Ref) bool {
	return len(r) == 32 && isLowercaseHex(string(r))
}

// isHex64 reports whether text is 64 lowercase hex digits, as a SHA-256 is written.
func isHex64(text string) bool {
	return len(text) == 64 && isLowercaseHex(text)
}

// isLowercaseHex reports whether text is lowercase hex digits alone.
func isLowercaseHex(text string) bool {
	for _, c := range []byte(text) {
		if (c < '0' || c > '9') && (c < 'a' || c > 'f') {
			return false
		}
	}
	return true
}
