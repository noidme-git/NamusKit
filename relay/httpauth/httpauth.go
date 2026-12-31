// Package httpauth checks the credential a client attaches to an HTTP request with NIP-98: a Nostr event of kind
// 27235, signed by the client's key, in base64 in the request's Authorization header after the scheme "Nostr", that
// names the request's URL and method, and the SHA-256 of its body when it has one. A server that accepts one knows
// which key sent the request.
//
// It checks values only: the caller gives it the header, the request as the server received it, a window and the
// time. It keeps nothing, so a credential passes more than once within its window; a server that must refuse a
// second use remembers the ID of each it accepts until that credential stops passing (Window.Ends).
//
// It also owns the header itself, for every credential that rides on the scheme "Nostr": ReadEvent reads the event
// such a header carries, in the encodings the credential's own rules name, so a check of another kind of event, such
// as a blob server's authorization, reads the header as Verify does.
//
// Level: atom.
package httpauth

import (
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"fmt"
	"strings"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// Kind is NIP-98's kind for an HTTP credential.
const Kind nostr.Kind = 27235

// The problems ReadEvent and Verify find, beside nostr's WrongID and BadSignature. A server answers each with 401
// Unauthorized, and may log which it was: none holds a value from the request.
const (
	// NoCredential is a header that isn't the scheme "Nostr", its ASCII letters in any case, then a space and a
	// credential.
	NoCredential strict.Problem = "no Nostr credential"
	// NotBase64 is a credential that isn't base64 in an encoding its reader takes: for Verify, the standard alphabet,
	// with its padding.
	NotBase64 strict.Problem = "credential isn't base64"
	// NotAnEvent is a credential that isn't an event ParseEvent reads. The error ReadEvent and Verify return wraps
	// ParseEvent's too.
	NotAnEvent strict.Problem = "credential isn't an event"
	// WrongKind is an event of another kind than 27235.
	WrongKind strict.Problem = "credential isn't kind 27235"
	// OutsideWindow is an event whose created_at is outside the window around the time of the check.
	OutsideWindow strict.Problem = "credential's date is outside the window"
	// WrongURL is an event with no u tag, more than one, or one that isn't the request's URL exactly.
	WrongURL strict.Problem = "credential names another URL"
	// WrongMethod is an event with no method tag, more than one, or one that isn't the request's method exactly.
	WrongMethod strict.Problem = "credential names another method"
	// WrongPayload is an event with more than one payload tag, or one that isn't the SHA-256 of the request's body
	// (empty or not) in lowercase hex, or none when the request has a body.
	WrongPayload strict.Problem = "credential names another body"
)

// Request is what a credential must name: the request as the server received it.
type Request struct {
	// Method is the request's method, exactly as the client sent it, such as "GET" or "PUT".
	Method string
	// URL is the request's absolute URL: the server's own origin, from its configuration, then the path and the
	// query exactly as the client sent them. Never take the origin from the request's Host header, which the client
	// writes: a credential made for another server would pass.
	URL string
	// Body is the request's body; nil or empty when it has none.
	Body []byte
}

// Window is how far from the time of the check a credential's created_at may be. NIP-98 suggests 60 seconds.
type Window struct {
	// Before is how long before that time it may be.
	Before time.Duration
	// After is how long after it, for a client whose clock runs ahead.
	After time.Duration
}

// Ends is when credential, an event Verify passes, stops passing: the first instant its created_at is more than
// w.Before ago. A server that takes a credential once remembers it until then, by this window or one that ends sooner,
// so no copy of it passes once the server has forgotten it.
func (w Window) Ends(credential nostr.Event) time.Time {
	return time.Unix(credential.CreatedAt, 0).Add(w.Before).Add(1)
}

// Verify reads header, the value of a request's Authorization header, as a NIP-98 credential for request, checked at
// now, and returns its event when it passes, so the caller knows the key that sent the request: the event's PubKey.
// It checks in NIP-98's order, then the body and the signature: the event is kind 27235; its created_at is from
// window.Before before now to window.After after it; it has one u tag, exactly request.URL; one method tag, exactly
// request.Method; a payload tag that is the SHA-256 of request.Body in lowercase hex when the body isn't empty, and
// when the event gives one anyway; and its ID and signature verify. It returns the first problem it finds, or
// nostr's WrongID or BadSignature. The signature is checked last because it costs far more than the rest.
func Verify(header string, request Request, window Window, now time.Time) (nostr.Event, error) {
	event, err := ReadEvent(header, base64.StdEncoding)
	if err != nil {
		return nostr.Event{}, err
	}
	if err := check(event, request, window, now); err != nil {
		return nostr.Event{}, err
	}
	if err := event.Verify(); err != nil {
		return nostr.Event{}, err
	}
	return event, nil
}

// ReadEvent reads header, the value of a request's Authorization header, as the scheme "Nostr", its ASCII letters in
// any case, then one or more spaces and a credential: an event's JSON in base64, in the first of encodings that reads
// it whole, each strictly, so the bits after the last byte are zero. It returns the event as nostr.ParseEvent reads
// it, and checks nothing the event says, nor its signature: that's the caller's, by the rules of the credential's
// kind. It returns NoCredential, NotBase64, which a credential with a line break in it is too, or NotAnEvent, which
// wraps ParseEvent's refusal.
func ReadEvent(header string, encodings ...*base64.Encoding) (nostr.Event, error) {
	scheme, credential, found := strings.Cut(header, " ")
	credential = strings.TrimLeft(credential, " ")
	if !found || !isNostrScheme(scheme) || credential == "" {
		return nostr.Event{}, NoCredential
	}
	// The decoders skip line breaks, so they're refused here: a credential is one run of base64.
	if strings.ContainsAny(credential, "\r\n") {
		return nostr.Event{}, NotBase64
	}
	for _, encoding := range encodings {
		raw, err := encoding.Strict().DecodeString(credential)
		if err != nil {
			continue
		}
		event, err := nostr.ParseEvent(raw)
		if err != nil {
			return nostr.Event{}, fmt.Errorf("%w: %w", NotAnEvent, err)
		}
		return event, nil
	}
	return nostr.Event{}, NotBase64
}

// isNostrScheme reports whether scheme is "Nostr" with its ASCII letters in any case. A scheme is an ASCII token,
// compared without case in ASCII alone (RFC 9110), so a letter Unicode folds to one of its letters, such as the long
// s for an s, makes another scheme: one a proxy that compares in ASCII doesn't take for this one.
func isNostrScheme(scheme string) bool {
	const lowercase = "nostr"
	if len(scheme) != len(lowercase) {
		return false
	}
	for index := range len(lowercase) {
		// Setting bit 5 lowercases an uppercase ASCII letter, and turns no byte but a letter's two cases into it.
		if scheme[index]|0x20 != lowercase[index] {
			return false
		}
	}
	return true
}

// check runs every check but the signature's on a credential's event.
func check(event nostr.Event, request Request, window Window, now time.Time) error {
	payloads := event.TagValues("payload")
	bodyHash := sha256.Sum256(request.Body)
	switch {
	case event.Kind != Kind:
		return WrongKind
	case !now.Before(window.Ends(event)) || time.Unix(event.CreatedAt, 0).After(now.Add(window.After)):
		return OutsideWindow
	case !isOnly(event.TagValues("u"), request.URL):
		return WrongURL
	case !isOnly(event.TagValues("method"), request.Method):
		return WrongMethod
	case len(payloads) == 0 && len(request.Body) > 0,
		len(payloads) > 0 && !isOnly(payloads, hex.EncodeToString(bodyHash[:])):
		return WrongPayload
	}
	return nil
}

// isOnly reports whether values holds one value, want.
func isOnly(values []string, want string) bool {
	return len(values) == 1 && values[0] == want
}
