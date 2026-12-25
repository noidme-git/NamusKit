package config

import (
	"strings"

	"github.com/noidme-git/NamusKit/relay/strict"
)

// The shapes of a key written inline.
const (
	// hexKeyDigits is how many hex digits in a row make a raw key: 32 bytes.
	hexKeyDigits = 64
	// bech32Checksum is the fewest characters any bech32 string has after its "1": its checksum.
	bech32Checksum = 6
	// shortestToken is the fewest characters after "Bearer" that make a credential rather than a word.
	shortestToken = 16
)

// RefuseInlineKeys is the option that makes strict refuse, with InlineKey, a value shaped like a key, wherever a
// profile or an instance file gives it: as an object's key, a string or a number, in a field of any type. A value
// is key-shaped when it holds
//
//   - 64 or more hex digits in a row: a raw key, and also a public key or a hash, which belong in a list file;
//   - "nsec1" and bech32 characters: a Nostr secret key, whole or cut short;
//   - "-----BEGIN": a PEM block, such as a private key or a certificate;
//   - "Bearer", a space and a token of 16 or more characters: an HTTP credential.
//
// Letters match in either case. A document names a secret with "#secret:name" instead.
func RefuseInlineKeys() strict.Option {
	return strict.RefuseText(InlineKey, isKeyShaped)
}

// isKeyShaped reports whether text holds a key's shape.
func isKeyShaped(text string) bool {
	lower := strings.ToLower(text)
	return hasHexKey(lower) || hasNostrSecret(lower) || strings.Contains(lower, "-----begin") || hasBearerToken(lower)
}

// hasHexKey reports whether text holds a raw key's run of hex digits.
func hasHexKey(text string) bool {
	run := 0
	for _, c := range []byte(text) {
		if c >= '0' && c <= '9' || c >= 'a' && c <= 'f' {
			if run++; run >= hexKeyDigits {
				return true
			}
		} else {
			run = 0
		}
	}
	return false
}

// hasNostrSecret reports whether text, in lower case, holds "nsec1" and at least a bech32 checksum's worth of
// bech32 characters.
func hasNostrSecret(text string) bool {
	for {
		_, after, found := strings.Cut(text, "nsec1")
		if !found {
			return false
		}
		if leading(after, isBech32) >= bech32Checksum {
			return true
		}
		text = after
	}
}

// hasBearerToken reports whether text, in lower case, holds the word "bearer", spaces, and a token long enough to
// be a credential. The word stands on its own: no letter comes before it in text, so "forbearer" and the second
// "bearer" of "bearerbearer" aren't it.
func hasBearerToken(text string) bool {
	for start := 0; ; start++ {
		found := strings.Index(text[start:], "bearer")
		if found < 0 {
			return false
		}
		start += found
		isWord := start == 0 || !isLetter(text[start-1])
		after := text[start+len("bearer"):]
		spaces := leading(after, isSpace)
		if isWord && spaces > 0 && leading(after[spaces:], isTokenCharacter) >= shortestToken {
			return true
		}
	}
}

// leading counts the bytes at the start of text that match.
func leading(text string, match func(byte) bool) int {
	count := 0
	for count < len(text) && match(text[count]) {
		count++
	}
	return count
}

// isBech32 reports whether a lower-case byte is one of bech32's data characters.
func isBech32(c byte) bool {
	return strings.IndexByte("qpzry9x8gf2tvdw0s3jn54khce6mua7l", c) >= 0
}

// isLetter reports whether a byte is an ASCII letter.
func isLetter(c byte) bool {
	return c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z'
}

// isSpace reports whether a byte is a space or a tab.
func isSpace(c byte) bool {
	return c == ' ' || c == '\t'
}

// isTokenCharacter reports whether a byte may be part of a bearer token (RFC 6750's b64token).
func isTokenCharacter(c byte) bool {
	return isLetter(c) || c >= '0' && c <= '9' || strings.IndexByte("-._~+/=", c) >= 0
}
