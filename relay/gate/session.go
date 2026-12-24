package gate

import "slices"

// Session is what the gate knows of one connection when a rule decides: the keys it logged in as (NIP-42), and what
// the relay keeps of the keys that log in to it, on every connection.
type Session struct {
	// Logins are the keys the connection logged in as, each a public key as 64 lowercase hex digits.
	Logins []string
	// Claims is what the relay keeps of keys' logins on every connection. Nil counts every key as claimed, the safe
	// reading: the recipient rule then passes only the connection's own keys.
	Claims Claims
}

// Claims is what a relay keeps of the keys that log in to it, on every connection: the record the recipient rule
// reads.
type Claims interface {
	// Claimed reports whether key, as 64 lowercase hex digits, has logged in to the relay, on any connection.
	Claimed(key string) bool
}

// hasLogin reports whether the connection logged in as any key.
func (s Session) hasLogin() bool {
	return len(s.Logins) > 0
}

// loggedInAs reports whether the connection logged in as key.
func (s Session) loggedInAs(key string) bool {
	return slices.Contains(s.Logins, key)
}

// loggedInAsAny reports whether the connection logged in as one of keys.
func (s Session) loggedInAsAny(keys []string) bool {
	return slices.ContainsFunc(s.Logins, func(login string) bool { return slices.Contains(keys, login) })
}

// claimed reports whether key has logged in to the relay, counting every key as claimed when there's no record.
func (s Session) claimed(key string) bool {
	return s.Claims == nil || s.Claims.Claimed(key)
}
