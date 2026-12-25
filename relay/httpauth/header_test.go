package httpauth_test

import (
	"encoding/base64"
	"encoding/json"
	"errors"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/httpauth"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// ReadEvent reads the event a Nostr header carries in whichever of the encodings it's given the credential is in,
// and refuses one in any other, so each scheme that rides on the header names its own encodings.
func TestReadEvent(t *testing.T) {
	alice := nostrtest.NewSigner("alice")
	event := credential(t, alice, nil)
	raw, err := json.Marshal(event)
	if err != nil {
		t.Fatalf("json.Marshal: %v", err)
	}
	standard := []*base64.Encoding{base64.StdEncoding}
	both := []*base64.Encoding{base64.RawURLEncoding, base64.StdEncoding}
	// An event whose JSON holds a character that base64 writes with + or / in the standard alphabet and - or _ in
	// the URL's, so the two alphabets give different text for it.
	marked := credential(t, alice, func(e *nostr.Event) { e.Content = "~~~~~~??????" })
	markedRaw, err := json.Marshal(marked)
	if err != nil {
		t.Fatalf("json.Marshal: %v", err)
	}
	if !strings.ContainsAny(base64.StdEncoding.EncodeToString(markedRaw), "+/") {
		t.Fatalf("the marked event's base64 has neither + nor /")
	}
	tests := []struct {
		name      string
		header    string
		encodings []*base64.Encoding
		want      nostr.Event
		wantErr   error
	}{
		{"base64 when it's the one encoding", "Nostr " + base64.StdEncoding.EncodeToString(raw), standard, event, nil},
		{"base64 when it's the second", "Nostr " + base64.StdEncoding.EncodeToString(markedRaw), both, marked, nil},
		{"base64url when it's the first", "Nostr " + base64.RawURLEncoding.EncodeToString(markedRaw), both, marked,
			nil},
		{"base64url when only base64 is taken", "Nostr " + base64.RawURLEncoding.EncodeToString(markedRaw),
			standard, nostr.Event{}, httpauth.NotBase64},
		{"no encodings", "Nostr " + base64.StdEncoding.EncodeToString(raw), nil, nostr.Event{}, httpauth.NotBase64},
		{"another scheme", "Bearer " + base64.StdEncoding.EncodeToString(raw), both, nostr.Event{},
			httpauth.NoCredential},
		{"a line break in base64url", "Nostr " + base64.RawURLEncoding.EncodeToString(raw)[:8] + "\r\n" +
			base64.RawURLEncoding.EncodeToString(raw)[8:], both, nostr.Event{}, httpauth.NotBase64},
		{"base64url of no event", "Nostr " + base64.RawURLEncoding.EncodeToString([]byte(`{"kind":1}`)), both,
			nostr.Event{}, httpauth.NotAnEvent},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzReadEvent", []byte(test.header))
			got, err := httpauth.ReadEvent(test.header, test.encodings...)
			if !errors.Is(err, test.wantErr) {
				t.Fatalf("ReadEvent: got %v, want %v", err, test.wantErr)
			}
			if got.ID != test.want.ID || got.Content != test.want.Content {
				t.Errorf("ReadEvent: got the event %q, want %q", got.ID, test.want.ID)
			}
		})
	}
}
