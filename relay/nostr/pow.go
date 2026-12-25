package nostr

import "math/bits"

// idBits is how many bits an event's ID has: the most leading zeros it can have.
const idBits = 256

// Difficulty is the event's proof of work as NIP-13 counts it: the number of leading zero bits of its ID, from 0 to
// 256. It reads the ID as the event gives it, and Verify checks that it's the event's hash. A relay that asks for
// work counts no more than the event's CommittedTarget, so a hash luckier than the target its author mined for
// counts as that target.
func (e Event) Difficulty() int {
	zeros := 0
	for _, c := range []byte(e.ID) {
		digit, isDigit := hexValue(c)
		if !isDigit {
			return zeros
		}
		if digit != 0 {
			return zeros + bits.LeadingZeros8(digit) - 4
		}
		zeros += 4
	}
	return zeros
}

// CommittedTarget is the difficulty the event's author mined for, as its nonce tag commits it (NIP-13): the second
// value, after the nonce, of its first nonce tag with a value, a decimal from 0 to 256 with no sign and no leading
// zero. It returns false when the event commits none: it has no nonce tag, or its first has no target or one that
// isn't such a number.
func (e Event) CommittedTarget() (int, bool) {
	for tag := range e.tagsNamed("nonce") {
		if len(tag) < 3 {
			return 0, false
		}
		target, isTarget := parseDecimal(tag[2], idBits)
		return int(target), isTarget
	}
	return 0, false
}

// hexValue is the value of a lowercase hex digit; false for any other byte.
func hexValue(c byte) (uint8, bool) {
	switch {
	case '0' <= c && c <= '9':
		return c - '0', true
	case 'a' <= c && c <= 'f':
		return c - 'a' + 10, true
	}
	return 0, false
}
