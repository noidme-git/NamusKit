package blobauth_test

import (
	"errors"
	"net/url"
	"reflect"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/blobauth"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/vectors"
)

// blossomAuthInput is what the kit's Blossom client signs an authorization for: what it asks to do to which blob, on
// which server, by whose key, when, and for how long.
type blossomAuthInput struct {
	Action          string `json:"action"`
	Author          string `json:"author"`
	CreatedAt       int64  `json:"createdAt"`
	LifetimeSeconds int64  `json:"lifetimeSeconds"`
	Server          string `json:"server"`
	SHA256          string `json:"sha256"`
}

// blossomAuthExpect is what the client sends: the Authorization header's value, and the signed event it carries.
type blossomAuthExpect struct {
	Authorization string      `json:"authorization"`
	Event         nostr.Event `json:"event"`
}

// Every authorization the kit's Blossom client makes passes the server it's for, as the kit sends it: on a server
// named by the host of the case's URL, which takes uploads from the case's author alone and authorizations as long
// as the client gives them, the header reads as the case's event, by the case's author, for the case's action and
// blob, from the second it's signed to the last second of its life, and it has expired at the expiration the client
// writes. The kit has written the area, so a run without it fails.
func TestBlossomAuthVectors(t *testing.T) {
	vectors.Require(t, "blossom-auth").Run(t, func(t *testing.T, c vectors.Case) {
		var input blossomAuthInput
		var expect blossomAuthExpect
		c.Decode(t, &input, &expect)
		address, err := url.Parse(input.Server)
		if err != nil || address.Hostname() == "" {
			t.Fatalf("server %q isn't a URL with a host: %v", input.Server, err)
		}
		uploaders, err := blobauth.Allowlist(input.Author)
		if err != nil {
			t.Fatalf("Allowlist(%q): %v", input.Author, err)
		}
		signed := time.Unix(input.CreatedAt, 0)
		life := time.Duration(input.LifetimeSeconds) * time.Second
		now := signed
		auth, err := blobauth.New(blobauth.Config{
			Servers:   []string{address.Hostname()},
			MaxLife:   life,
			Uploaders: uploaders,
		}, func() time.Time { return now })
		if err != nil {
			t.Fatalf("New for server %q: %v", address.Hostname(), err)
		}
		request := blobauth.Request{Verb: blobauth.Verb(input.Action), Hash: input.SHA256}

		got, err := auth.Check(expect.Authorization, request)
		if err != nil || !reflect.DeepEqual(got, expect.Event) {
			t.Fatalf("Check at its signing, for %+v = %+v, %v; want %+v", request, got, err, expect.Event)
		}
		if got.PubKey != input.Author {
			t.Fatalf("Check gave the key %q; want the author %q", got.PubKey, input.Author)
		}
		now = signed.Add(life - time.Second)
		if _, err := auth.Check(expect.Authorization, request); err != nil {
			t.Fatalf("Check in the last second of its life, %v after its signing: %v", life-time.Second, err)
		}
		now = signed.Add(life)
		if _, err := auth.Check(expect.Authorization, request); !errors.Is(err, blobauth.Expired) {
			t.Fatalf("Check at its expiration, %v after its signing: %v; want %v", life, err, blobauth.Expired)
		}
	})
}
