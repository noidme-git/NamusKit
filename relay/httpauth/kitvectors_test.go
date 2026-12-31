package httpauth_test

import (
	"encoding/json"
	"errors"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/httpauth"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/vectors"
)

// httpAuthInput is a request the kit signs a credential for: its author's public key, when it signs, the request's
// method and URL as the app gives them, and its body, when it has one.
type httpAuthInput struct {
	Author    string  `json:"author"`
	CreatedAt int64   `json:"createdAt"`
	Method    string  `json:"method"`
	URL       string  `json:"url"`
	Body      *string `json:"body"`
}

// httpAuthExpect is the credential the kit makes: the Authorization header's value, and the signed event it carries.
type httpAuthExpect struct {
	Authorization string          `json:"authorization"`
	Event         json.RawMessage `json:"event"`
}

// nip98Window is the window NIP-98 suggests: a credential dated within a minute of the time it's checked at.
var nip98Window = httpauth.Window{Before: time.Minute, After: time.Minute}

// Verify takes every credential the kit makes for the request it was made for, checked when it was signed, and gives
// the kit's event, so a server knows the request came from the case's author. A client never sends a URL's fragment,
// so the server checks the URL without it, as the kit's u tag names it. The credential names its request exactly: the
// method as it's written, the URL to the byte, and the body by its hash, so the same credential is refused for any
// other. The kit has written the area, so a run without it fails.
func TestHTTPAuthVectors(t *testing.T) {
	vectors.Require(t, "http-auth").Run(t, func(t *testing.T, c vectors.Case) {
		var input httpAuthInput
		var expect httpAuthExpect
		c.Decode(t, &input, &expect)
		want, err := nostr.ParseEvent(expect.Event)
		if err != nil {
			t.Fatalf("its event: %v", err)
		}
		sent, _, _ := strings.Cut(input.URL, "#")
		request := httpauth.Request{Method: input.Method, URL: sent}
		if input.Body != nil {
			request.Body = []byte(*input.Body)
		}
		signed := time.Unix(input.CreatedAt, 0)
		got, err := httpauth.Verify(expect.Authorization, request, nip98Window, signed)
		if err != nil {
			t.Fatalf("Verify: %v", err)
		}
		if got.ID != want.ID || got.Sig != want.Sig || got.PubKey != input.Author {
			t.Fatalf("Verify gives the event %s by %s; want the kit's %s by %s", got.ID, got.PubKey, want.ID,
				input.Author)
		}
		others := []struct {
			name    string
			request httpauth.Request
			want    error
		}{
			{"its method in lower case", httpauth.Request{Method: strings.ToLower(request.Method), URL: request.URL,
				Body: request.Body}, httpauth.WrongMethod},
			{"its URL with a slash more", httpauth.Request{Method: request.Method, URL: request.URL + "/",
				Body: request.Body}, httpauth.WrongURL},
			{"its body with a byte more", httpauth.Request{Method: request.Method, URL: request.URL,
				Body: append(slices.Clone(request.Body), '.')}, httpauth.WrongPayload},
		}
		for _, other := range others {
			_, err := httpauth.Verify(expect.Authorization, other.request, nip98Window, signed)
			if !errors.Is(err, other.want) {
				t.Errorf("Verify for a request with %s: %v; want %v", other.name, err, other.want)
			}
		}
	})
}
