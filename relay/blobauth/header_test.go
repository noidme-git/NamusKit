package blobauth_test

import (
	"encoding/base64"
	"encoding/json"
	"errors"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/blobauth"
	"github.com/noidme-git/NamusKit/relay/httpauth"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// The header carries the event in base64url, as BUD-11 writes it, or in base64, as clients written before it do:
// in either alphabet, with or without its padding, but in one alphabet, and in one run.
func TestCheckReadsBothEncodings(t *testing.T) {
	alice := nostrtest.NewSigner("alice")
	// The content makes the event's base64 hold + and /, which base64url writes as - and _, and its length one that
	// base64 pads.
	var event nostr.Event
	var raw []byte
	for _, suffix := range []string{"", "!", "!!"} {
		event = authorization(t, alice, func(e *nostr.Event) { e.Content = "~~~~~~??????" + suffix })
		var err error
		if raw, err = json.Marshal(event); err != nil {
			t.Fatalf("json.Marshal: %v", err)
		}
		if len(raw)%3 != 0 {
			break
		}
	}
	standard := base64.StdEncoding.EncodeToString(raw)
	if !strings.ContainsAny(standard, "+/") || !strings.HasSuffix(standard, "=") {
		t.Fatalf("the event's base64 needs + or / and padding")
	}
	urlSafe := base64.RawURLEncoding.EncodeToString(raw)
	mixed := strings.Replace(urlSafe, "-", "+", 1)
	if mixed == urlSafe {
		mixed = strings.Replace(urlSafe, "_", "/", 1)
	}
	tests := []struct {
		name       string
		credential string
		want       error
	}{
		{"base64url without its padding, as BUD-11 writes it", urlSafe, nil},
		{"base64url with its padding", base64.URLEncoding.EncodeToString(raw), nil},
		{"base64 with its padding", standard, nil},
		{"base64 without its padding", base64.RawStdEncoding.EncodeToString(raw), nil},
		{"the two alphabets mixed", mixed, httpauth.NotBase64},
		{"base64url with a line break", urlSafe[:12] + "\n" + urlSafe[12:], httpauth.NotBase64},
		{"padding on a run that needs none", urlSafe + "====", httpauth.NotBase64},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzCheck", []byte("Nostr "+test.credential))
			auth := newAuth(t, testkit.NewManualClock(time.Unix(checkedAt, 0)), blobauth.Config{})
			got, err := auth.Check("Nostr "+test.credential, uploadPhoto)
			if !errors.Is(err, test.want) {
				t.Fatalf("Check: got %v, want %v", err, test.want)
			}
			if err == nil && got.ID != event.ID {
				t.Errorf("Check: got the event %s, want %s", got.ID, event.ID)
			}
		})
	}
}
