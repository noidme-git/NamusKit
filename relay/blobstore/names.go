package blobstore

import (
	"strings"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

// hashesNamed calls yield with the hash of each blob event names at one of origins, as often as it names it: by a URL
// that is the origin, a slash and the blob's hash, 64 lowercase hex digits, ending there or with an extension, as
// BUD-01 gives a blob's URL, in any value of any of its tags, such as an image tag's or an imeta tag's "url" entry, or
// in its text. A URL starts at the text's start or after a character no URL holds, so one inside another URL's path
// names nothing; and its hash ends at the text's end or a character no hash holds, so 64 digits of a longer run, or
// digits in capitals, name nothing. origins have no slash at their ends.
func hashesNamed(event nostr.Event, origins []string, yield func(hash string)) {
	for _, tag := range event.Tags {
		for index, value := range tag {
			if index > 0 {
				urlsIn(value, origins, yield)
			}
		}
	}
	urlsIn(event.Content, origins, yield)
}

// urlsIn calls yield with the hash of each blob's URL at one of origins in text, as hashesNamed says.
func urlsIn(text string, origins []string, yield func(hash string)) {
	for _, origin := range origins {
		prefix := origin + "/"
		for at := 0; ; {
			found := strings.Index(text[at:], prefix)
			if found < 0 {
				break
			}
			start := at + found
			at = start + len(prefix)
			if start > 0 && isURLByte(text[start-1]) {
				continue
			}
			rest := text[at:]
			if len(rest) < 64 || checkHash(rest[:64]) != nil {
				continue
			}
			if len(rest) > 64 && rest[64] != '.' && isURLByte(rest[64]) {
				continue
			}
			yield(rest[:64])
		}
	}
}

// isURLByte reports whether b may sit inside a URL's scheme, host or path segment: a letter, a digit, or one of the
// marks those take, and not the "?" or "#" that end a path.
func isURLByte(b byte) bool {
	return 'a' <= b && b <= 'z' || 'A' <= b && b <= 'Z' || '0' <= b && b <= '9' || strings.IndexByte("-._~%+/:", b) >= 0
}
