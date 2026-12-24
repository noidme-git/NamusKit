package blobauth

import (
	"fmt"
	"time"

	"github.com/noidme-git/NamusKit/relay/contract"
)

// Uploaders decides which keys a server takes uploads from: Anyone, the keys on an Allowlist, or the keys its relay
// knows (RelayKnown); or a policy of the server's own. Auth asks it only of a key whose signature it has checked,
// and only for a request that stores a blob: an upload or media. Several goroutines may ask it at once.
type Uploaders interface {
	// MayUpload reports whether key, a public key as 64 lowercase hex digits, may upload at now.
	MayUpload(key string, now time.Time) bool
}

// Anyone lets every key upload, as for a server whose clients sign each upload with a key made for it alone.
func Anyone() Uploaders {
	return anyone{}
}

// anyone lets every key upload.
type anyone struct{}

// MayUpload lets key upload.
func (anyone) MayUpload(string, time.Time) bool {
	return true
}

// Allowlist lets the keys given upload, and no other. It refuses a key that isn't 64 lowercase hex digits, which no
// signed key could ever match.
func Allowlist(keys ...string) (Uploaders, error) {
	allowed := make(allowlist, len(keys))
	for index, key := range keys {
		if !isLowercaseHex(key, 64) {
			return nil, fmt.Errorf("%w: allowlist key %d isn't 64 lowercase hex digits", ErrConfig, index)
		}
		allowed[key] = struct{}{}
	}
	return allowed, nil
}

// allowlist lets the keys it holds upload.
type allowlist map[string]struct{}

// MayUpload reports whether the allowlist holds key.
func (a allowlist) MayUpload(key string, _ time.Time) bool {
	_, allowed := a[key]
	return allowed
}

// RelayKnown lets the keys known tells of upload: those the server's relay knows, as when they have logged in to its
// gate or have an event it accepted, for as long as it knows them. So a new seller's first photo passes once they
// have logged in, before any listing of theirs is on the relay. With no known keys to ask, it lets no key upload.
func RelayKnown(known contract.KnownKeys) Uploaders {
	return relayKnown{known: known}
}

// relayKnown lets the keys its relay knows upload.
type relayKnown struct {
	known contract.KnownKeys
}

// MayUpload reports whether the relay knows key at now.
func (r relayKnown) MayUpload(key string, now time.Time) bool {
	return r.known != nil && r.known.IsKnown(key, now)
}

// isLowercaseHex reports whether text is exactly length lowercase hex digits.
func isLowercaseHex(text string, length int) bool {
	if len(text) != length {
		return false
	}
	for _, c := range []byte(text) {
		if !('0' <= c && c <= '9' || 'a' <= c && c <= 'f') {
			return false
		}
	}
	return true
}
