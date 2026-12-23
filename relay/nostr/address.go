package nostr

import (
	"strconv"
	"strings"
)

// Address names an event that newer versions replace, whichever version is newest (NIP-01): the kind, the author's
// public key and, for an addressable kind, the event's d tag. Its text is "kind:pubkey:d", as an "a" tag gives it,
// with an empty d for a replaceable kind.
type Address struct {
	// Kind is a replaceable or addressable kind.
	Kind Kind
	// PubKey is the author's public key, as 64 lowercase hex digits.
	PubKey string
	// Identifier is the value of the event's d tag, which may hold any text, colons too; it's empty for a replaceable
	// kind.
	Identifier string
}

// ParseAddress reads text as an address: the kind in decimal, with no sign and no leading zero, from 0 to 65,535; a
// colon; the public key as 64 lowercase hex digits; a colon; and the d, which is the rest of the text. It returns
// NotAnAddress for text that isn't one, and NotAddressable for an address no event has: one of a regular or
// ephemeral kind, or of a replaceable kind with a d.
func ParseAddress(text string) (Address, error) {
	kindText, rest, found := strings.Cut(text, ":")
	if !found || !isKindNumber(kindText) {
		return Address{}, NotAnAddress
	}
	pubKey, identifier, found := strings.Cut(rest, ":")
	if !found || !isLowercaseHex(pubKey, 64) {
		return Address{}, NotAnAddress
	}
	number, _ := strconv.Atoi(kindText)
	address := Address{Kind: Kind(number), PubKey: pubKey, Identifier: identifier}
	switch address.Kind.Class() {
	case Addressable:
		return address, nil
	case Replaceable:
		if identifier == "" {
			return address, nil
		}
	}
	return Address{}, NotAddressable
}

// String is the address's text, "kind:pubkey:d".
func (a Address) String() string {
	return strconv.Itoa(int(a.Kind)) + ":" + a.PubKey + ":" + a.Identifier
}

// Address is the event's address, when its kind is replaceable or addressable: its kind, its author and, for an
// addressable kind, the value of its first d tag, or nothing when it has none. It returns false for a regular or
// ephemeral kind, whose events have no address.
func (e Event) Address() (Address, bool) {
	address := Address{Kind: e.Kind, PubKey: e.PubKey}
	switch e.Kind.Class() {
	case Replaceable:
		return address, true
	case Addressable:
		for _, tag := range e.Tags {
			if len(tag) > 0 && tag[0] == "d" {
				if len(tag) > 1 {
					address.Identifier = tag[1]
				}
				break
			}
		}
		return address, true
	}
	return Address{}, false
}

// isKindNumber reports whether text writes a kind as an address does: decimal digits, with no sign and no leading
// zero, from 0 to 65,535.
func isKindNumber(text string) bool {
	if text == "" || len(text) > 5 || len(text) > 1 && text[0] == '0' {
		return false
	}
	for _, c := range []byte(text) {
		if c < '0' || c > '9' {
			return false
		}
	}
	number, _ := strconv.Atoi(text)
	return Kind(number).isValid()
}
