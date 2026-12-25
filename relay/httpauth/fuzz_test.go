package httpauth_test

import (
	"encoding/base64"
	"errors"
	"reflect"
	"regexp"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/httpauth"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// everyEncoding is the four encodings a credential that rides on the scheme may come in, in the order a reader that
// takes them all tries them, as a blob server's does: base64url without its padding and with it, then base64 with its
// padding and without it.
func everyEncoding() []*base64.Encoding {
	return []*base64.Encoding{base64.RawURLEncoding, base64.URLEncoding, base64.StdEncoding, base64.RawStdEncoding}
}

// newScheme is the start ReadEvent's doc gives a header, written apart from the code: the scheme "Nostr", each of its
// letters in either ASCII case, spelled out since a case-blind expression also takes letters Unicode folds to them;
// one or more spaces; and a credential, the rest, which starts with something else.
func newScheme() *regexp.Regexp {
	return regexp.MustCompile(`(?s)^[Nn][Oo][Ss][Tt][Rr] +([^ ].*)$`)
}

// headerCost is the most memory reading a header of n bytes may allocate: 64 bytes for each of its bytes, which
// covers decoding it in each of four encodings and reading the event it holds token by token, and 64 KiB for the
// readers' own tables and the runtime's work meanwhile. However the header is made, reading it costs no more than
// its length allows: it can claim nothing that makes a reader allocate beyond it.
func headerCost(n int) uint64 {
	return 64*uint64(n) + 64<<10
}

// FuzzReadEvent reads any header as a credential, in base64 alone, as Verify does, and in every encoding, as a blob
// server does, and holds ReadEvent to its doc, apart from the code: a header that doesn't start with the scheme and a
// credential (newScheme) is NoCredential; a credential with a line break, or that no encoding reads whole and
// strictly, which is to say that encoding doesn't write its bytes again as the same text, is NotBase64; bytes that
// nostr.ParseEvent refuses are NotAnEvent, wrapping its refusal, within strict's bounds; and anything else is the
// event ParseEvent reads in the first encoding that reads the credential. Reading a header allocates no more than
// headerCost allows. Its seeds hold every header a unit table reads.
func FuzzReadEvent(f *testing.F) {
	// Beside the unit tables' headers: the scheme and a credential in each of the encodings' alphabets, a credential
	// nested one deeper than strict reads, and spaces and a tab around a credential.
	testkit.CheckSeeds(f, f.Name(),
		[]byte("NoStR "+base64.RawURLEncoding.EncodeToString([]byte(`{"kind":1}`))),
		[]byte("nostr "+base64.StdEncoding.EncodeToString([]byte(`["~~~???"]`))),
		[]byte("Nostr "+base64.StdEncoding.EncodeToString([]byte(strings.Repeat("[", 129)+strings.Repeat("]", 129)))),
		[]byte("Nostr \t"+base64.StdEncoding.EncodeToString([]byte(`{}`))+" "),
	)
	scheme := newScheme()
	f.Fuzz(func(t *testing.T, input []byte) {
		header := string(input)
		for _, encodings := range [][]*base64.Encoding{{base64.StdEncoding}, everyEncoding()} {
			var event nostr.Event
			var err error
			cost := testkit.Measure(func() { event, err = httpauth.ReadEvent(header, encodings...) })
			if limit := headerCost(len(header)); cost.Bytes > limit {
				t.Errorf("reading a header of %d bytes allocated %d bytes; at most %d", len(header), cost.Bytes, limit)
			}
			want, wantErr := readByTheDoc(scheme, header, encodings)
			switch {
			case wantErr == nil:
				if err != nil || !reflect.DeepEqual(event, want) {
					t.Errorf("ReadEvent in %d encodings = %+v, %v; want %+v", len(encodings), event, err, want)
				}
			case !errors.Is(err, wantErr):
				t.Errorf("ReadEvent in %d encodings: %v; want %v", len(encodings), err, wantErr)
			case wantErr == httpauth.NotAnEvent:
				refusals, isRefusals := errors.AsType[strict.Errors](err)
				if !isRefusals {
					t.Errorf("NotAnEvent wraps %v, not ParseEvent's refusal", err)
				}
				testkit.CheckRefusal(t, refusals)
			}
			if err != nil && !reflect.DeepEqual(event, nostr.Event{}) {
				t.Errorf("ReadEvent gave the event %+v with %v", event, err)
			}
		}
	})
}

// readByTheDoc reads a header as ReadEvent's doc says, apart from its code: what it should give, and the problem it
// should refuse it with, or nil.
func readByTheDoc(scheme *regexp.Regexp, header string, encodings []*base64.Encoding) (nostr.Event, error) {
	match := scheme.FindStringSubmatch(header)
	if match == nil {
		return nostr.Event{}, httpauth.NoCredential
	}
	credential := match[1]
	if strings.ContainsAny(credential, "\r\n") {
		return nostr.Event{}, httpauth.NotBase64
	}
	for _, encoding := range encodings {
		// A decoder that isn't strict skips line breaks and takes bits past the last byte; what it reads is read whole
		// and strictly when the encoding writes it as the credential again.
		raw, err := encoding.DecodeString(credential)
		if err != nil || encoding.EncodeToString(raw) != credential {
			continue
		}
		event, err := nostr.ParseEvent(raw)
		if err != nil {
			return nostr.Event{}, httpauth.NotAnEvent
		}
		return event, nil
	}
	return nostr.Event{}, httpauth.NotBase64
}

// FuzzVerify reads any header as a NIP-98 credential for a PUT with a body and a GET without one, at one time, and
// holds Verify to its doc, apart from the code: a header ReadEvent refuses in base64 is refused as it refuses it;
// otherwise the event's first problem in the doc's order: its kind, its date in the window, one u tag that is the URL,
// one method tag that is the method, a payload that is the body's hash when there's a body or a payload; then its ID
// and signature; and an event with none passes as ReadEvent read it. A tag counts as nostr's TagValues reads tags: by
// its first value, and not at all without one. A refusal's text stays within the bounds a refusal of strict's keeps,
// and comes with no event. Its seeds hold every header a unit table checks.
func FuzzVerify(f *testing.F) {
	testkit.CheckSeeds(f, f.Name())
	requests := []httpauth.Request{
		{Method: "PUT", URL: sampleURL, Body: sampleBody},
		{Method: "GET", URL: sampleURL},
	}
	const longestRefusal = (strict.MaximumRefusals + 1) * (strict.LongestPath + 64)
	f.Fuzz(func(t *testing.T, input []byte) {
		header := string(input)
		for _, request := range requests {
			event, err := httpauth.Verify(header, request, window, now)
			read, readErr := httpauth.ReadEvent(header, base64.StdEncoding)
			want := firstProblem(read, request)
			if want == nil {
				want = read.Verify()
			}
			switch {
			case readErr != nil:
				if err == nil || err.Error() != readErr.Error() || !reflect.DeepEqual(event, nostr.Event{}) {
					t.Errorf("Verify for a %s = %+v, %v; want ReadEvent's %v", request.Method, event, err, readErr)
				}
			case want == nil:
				if err != nil || !reflect.DeepEqual(event, read) {
					t.Errorf("Verify for a %s = %+v, %v; want %+v", request.Method, event, err, read)
				}
			case !errors.Is(err, want):
				t.Errorf("Verify for a %s: %v; want %v", request.Method, err, want)
			case len(err.Error()) > longestRefusal || !reflect.DeepEqual(event, nostr.Event{}):
				t.Errorf("Verify for a %s: a refusal of %d bytes, with the event %+v", request.Method,
					len(err.Error()), event)
			}
		}
	})
}

// firstProblem is what Verify's doc says is wrong with an event read from a header, first in its order and before the
// signature, for request: nil when nothing is.
func firstProblem(event nostr.Event, request httpauth.Request) error {
	payloads := tagValues(event, "payload")
	switch {
	case event.Kind != httpauth.Kind:
		return httpauth.WrongKind
	case event.CreatedAt < checkedAt-int64(window.Before.Seconds()) ||
		event.CreatedAt > checkedAt+int64(window.After.Seconds()):
		return httpauth.OutsideWindow
	case !isOne(tagValues(event, "u"), request.URL):
		return httpauth.WrongURL
	case !isOne(tagValues(event, "method"), request.Method):
		return httpauth.WrongMethod
	case len(request.Body) > 0 && !isOne(payloads, hashOf(request.Body)),
		len(payloads) > 0 && !isOne(payloads, hashOf(request.Body)):
		return httpauth.WrongPayload
	}
	return nil
}

// tagValues is the first value of each of the event's tags named name that has one, in its order.
func tagValues(event nostr.Event, name string) []string {
	var values []string
	for _, tag := range event.Tags {
		if len(tag) > 1 && tag[0] == name {
			values = append(values, tag[1])
		}
	}
	return values
}

// isOne reports whether values is want alone.
func isOne(values []string, want string) bool {
	return len(values) == 1 && values[0] == want
}
