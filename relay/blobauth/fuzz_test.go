package blobauth_test

import (
	"encoding/base64"
	"errors"
	"reflect"
	"slices"
	"strconv"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/blobauth"
	"github.com/noidme-git/NamusKit/relay/httpauth"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// fuzzRequests are what the fuzz test's requests do: each verb, on the photo, and a list, which names no blob.
func fuzzRequests() []blobauth.Request {
	return []blobauth.Request{
		uploadPhoto,
		getPhoto,
		{Verb: blobauth.VerbMedia, Hash: photo},
		{Verb: blobauth.VerbDelete, Hash: photo},
		{Verb: blobauth.VerbList},
	}
}

// checkCost is the most memory checking a header of n bytes may allocate: reading it, as httpauth's fuzz test
// bounds it, 64 bytes for each of its bytes; and 2 MiB for the signature's check, which nostr's Verify does on
// math/big in about 1.2 MiB, 1.4 MiB under the race detector, whatever the event, with the tables and the runtime's
// work meanwhile. Nothing an authorization claims makes the check allocate beyond its length.
func checkCost(n int) uint64 {
	return 64*uint64(n) + 2<<20
}

// FuzzCheck checks any header as an authorization for each of fuzzRequests, at the time the unit tests check at,
// by a server that lets alice alone upload, and holds Check and Accept to their docs, apart from the code: a header
// httpauth.ReadEvent refuses in every encoding is refused as it refuses it; otherwise the event's first problem in
// the doc's order (byTheDoc), then its ID and signature, then, for a request that stores a blob, a key that isn't
// alice's is NotAnUploader; and an event with none passes as ReadEvent read it, Accept takes it once, and from then
// on Check and Accept refuse it as Replayed. Checking allocates no more than checkCost allows, and a refusal comes
// with no event. Its seeds hold every header a unit table checks.
func FuzzCheck(f *testing.F) {
	testkit.CheckSeeds(f, f.Name())
	alice := nostrtest.NewSigner("alice")
	uploaders, err := blobauth.Allowlist(alice.PublicKey())
	if err != nil {
		f.Fatal(err)
	}
	f.Fuzz(func(t *testing.T, input []byte) {
		header := string(input)
		for _, request := range fuzzRequests() {
			auth := newAuth(t, testkit.NewManualClock(time.Unix(checkedAt, 0)), blobauth.Config{Uploaders: uploaders})
			var event nostr.Event
			var err error
			cost := testkit.Measure(func() { event, err = auth.Check(header, request) })
			if limit := checkCost(len(header)); cost.Bytes > limit {
				t.Errorf("checking a header of %d bytes allocated %d bytes; at most %d", len(header), cost.Bytes,
					limit)
			}
			read, readErr := httpauth.ReadEvent(header, base64.RawURLEncoding, base64.URLEncoding,
				base64.StdEncoding, base64.RawStdEncoding)
			want := byTheDoc(read, request)
			if want == nil {
				want = read.Verify()
			}
			if stores := request.Verb == blobauth.VerbUpload || request.Verb == blobauth.VerbMedia; want == nil &&
				stores && read.PubKey != alice.PublicKey() {
				want = blobauth.NotAnUploader
			}
			switch {
			case readErr != nil:
				if err == nil || err.Error() != readErr.Error() {
					t.Errorf("Check for %s: %v; want ReadEvent's %v", request.Verb, err, readErr)
				}
			case want != nil:
				if !errors.Is(err, want) {
					t.Errorf("Check for %s: %v; want %v", request.Verb, err, want)
				}
			case err != nil || !reflect.DeepEqual(event, read):
				t.Errorf("Check for %s = %+v, %v; want %+v", request.Verb, event, err, read)
			default:
				checkTakenOnce(t, auth, header, request, read)
			}
			if err != nil && !reflect.DeepEqual(event, nostr.Event{}) {
				t.Errorf("Check for %s gave the event %+v with %v", request.Verb, event, err)
			}
		}
	})
}

// checkTakenOnce checks that Accept takes header for request, which Check passes, as the event read, once, and that
// Check and Accept refuse it as Replayed from then on.
func checkTakenOnce(t *testing.T, auth *blobauth.Auth, header string, request blobauth.Request, read nostr.Event) {
	t.Helper()
	if event, err := auth.Accept(header, request); err != nil || !reflect.DeepEqual(event, read) {
		t.Errorf("Accept for %s, after Check passed: %+v, %v", request.Verb, event, err)
	}
	for _, use := range []func(string, blobauth.Request) (nostr.Event, error){auth.Check, auth.Accept} {
		if event, err := use(header, request); !errors.Is(err, blobauth.Replayed) || event.ID != "" {
			t.Errorf("used again for %s: %+v, %v; want Replayed", request.Verb, event, err)
		}
	}
}

// byTheDoc is what Check's doc says is wrong with an event read from a header, first in its order and before the
// signature, for request at the time the unit tests check at, by newAuth's server, with no allowance for a clock
// ahead: nil when nothing is. A tag counts as nostr's TagValues reads tags: by its first value, and not at all
// without one.
func byTheDoc(event nostr.Event, request blobauth.Request) error {
	verbs := []blobauth.Verb{blobauth.VerbGet, blobauth.VerbUpload, blobauth.VerbMedia, blobauth.VerbList,
		blobauth.VerbDelete}
	named := tagValues(event, "x")
	servers := tagValues(event, "server")
	switch {
	case event.Kind != blobauth.Kind:
		return blobauth.WrongKind
	case !slices.Contains(verbs, request.Verb) || !isOne(tagValues(event, "t"), string(request.Verb)):
		return blobauth.WrongVerb
	case request.Hash == "" && request.Verb != blobauth.VerbList,
		request.Hash != "" && !slices.Contains(named, request.Hash) && !(request.Verb == blobauth.VerbGet &&
			len(named) == 0):
		return blobauth.WrongBlob
	case len(servers) > 0 && !slices.ContainsFunc(servers, func(name string) bool { return asciiLower(name) == server }):
		return blobauth.WrongServer
	}
	expirations := tagValues(event, "expiration")
	if len(expirations) == 0 {
		return blobauth.NoExpiration
	}
	expiration, err := strconv.ParseInt(expirations[0], 10, 64)
	switch {
	case len(expirations) > 1 || err != nil || !isPlainDecimal(expirations[0]) || expiration > 1<<53-1:
		return nostr.BadExpiration
	case expiration <= checkedAt:
		return blobauth.Expired
	case expiration > checkedAt+int64(maxLife.Seconds()):
		return blobauth.ExpiresTooLate
	case event.CreatedAt > checkedAt:
		return blobauth.CreatedAhead
	}
	return nil
}

// isPlainDecimal reports whether text is a date as NIP-40's expiration writes one, by nostr's doc: decimal digits
// with no sign, and no leading zero but in 0 itself.
func isPlainDecimal(text string) bool {
	if text == "" || len(text) > 1 && text[0] == '0' {
		return false
	}
	for index := range len(text) {
		if text[index] < '0' || text[index] > '9' {
			return false
		}
	}
	return true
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

// asciiLower is text with its ASCII capitals lowered, and every other byte as it is, as a domain is compared.
func asciiLower(text string) string {
	lowered := []byte(text)
	for index, c := range lowered {
		if c >= 'A' && c <= 'Z' {
			lowered[index] = c + 'a' - 'A'
		}
	}
	return string(lowered)
}
