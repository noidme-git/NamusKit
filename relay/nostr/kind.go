package nostr

// Kind is what an event is, as a number from 0 to 65,535 (NIP-01). Its number also says how a relay keeps the
// kind's events: see Class.
type Kind int

// largestKind is the largest kind there is: NIP-01's kinds run from 0 to 65,535.
const largestKind Kind = 65535

// GiftWrap is NIP-59's gift wrap: a sealed event for the one recipient its p tag names, signed by a key made for it
// alone.
const GiftWrap Kind = 1059

// KindClass is how a relay keeps a kind's events (NIP-01).
type KindClass int

const (
	// Regular kinds' events are all kept.
	Regular KindClass = iota
	// Replaceable kinds' events are kept only in their newest version for each author: kinds 0, 3 and 10,000 to
	// 19,999. A replaceable event's address has no d.
	Replaceable
	// Ephemeral kinds' events are passed on and not kept: kinds 20,000 to 29,999.
	Ephemeral
	// Addressable kinds' events are kept only in their newest version for each author and d tag: kinds 30,000 to
	// 39,999.
	Addressable
)

// Class is how a relay keeps the kind's events. NIP-01 names kinds 1, 2, 4 to 44 and 1,000 to 9,999 regular, and a
// relay keeps any kind it doesn't name, from 45 to 999 and from 40,000 up, as regular too.
func (k Kind) Class() KindClass {
	switch {
	case k == 0 || k == 3 || k >= 10000 && k < 20000:
		return Replaceable
	case k >= 20000 && k < 30000:
		return Ephemeral
	case k >= 30000 && k < 40000:
		return Addressable
	}
	return Regular
}

// IsValid reports whether the kind is one NIP-01 has: 0 to 65,535.
func (k Kind) IsValid() bool {
	return k >= 0 && k <= largestKind
}
