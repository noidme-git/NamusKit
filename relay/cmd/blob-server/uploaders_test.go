package main

import (
	"errors"
	"net/http"
	"path/filepath"
	"strconv"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/blobauth"
	"github.com/noidme-git/NamusKit/relay/follow/followtest"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// TestRelayKnownUploaders: a namespace whose uploaders are relayKnown takes an upload from a key its relay knows, and
// refuses a key it doesn't with 403, before a byte is kept, at the upload and at its preflight alike; a key the relay
// knew for a while stops passing once that while is over, by the server's clock.
func TestRelayKnownUploaders(t *testing.T) {
	p := publicImages()
	p.Uploaders = uploadersRelayKnown
	f := newFixture(t, p)
	known := f.only().known
	known.Know(alice.PublicKey(), time.Time{})

	if answer := f.upload(alice, photo(t, 21)); answer.StatusCode != http.StatusCreated {
		t.Fatalf("a known key's upload answered %d (%q), want 201", answer.StatusCode, answer.Header.Get("X-Reason"))
	}
	unseen := photo(t, 22)
	wantRefusal(t, f.upload(bob, unseen), http.StatusForbidden, nostr.CodeRestricted, "")
	if f.only().holds(hashOf(unseen)) {
		t.Error("the store holds an unknown key's blob")
	}
	preflight := request(http.MethodHead, "/upload", nil, "X-SHA-256", hashOf(unseen),
		"X-Content-Length", strconv.Itoa(len(unseen)), "X-Content-Type", "image/jpeg",
		"Authorization", authorization(t, bob, blobauth.VerbUpload, f.clock.Now(), nil, hashOf(unseen)))
	wantRefusal(t, f.do(preflight), http.StatusForbidden, nostr.CodeRestricted, "")

	known.Know(bob.PublicKey(), f.clock.Now().Add(time.Hour))
	if answer := f.upload(bob, photo(t, 23)); answer.StatusCode != http.StatusCreated {
		t.Fatalf("a key known for the hour answered %d (%q), want 201", answer.StatusCode, answer.Header.Get("X-Reason"))
	}
	f.clock.Advance(time.Hour)
	wantRefusal(t, f.upload(bob, photo(t, 24)), http.StatusForbidden, nostr.CodeRestricted, "")
}

// TestRelayKnownByDefault: a relayKnown namespace with no known keys of its own knows the authors of its relay's
// events. Until it has read the relay's stored events, it can't vouch for a key it hasn't seen, so it tells the
// upload to come back later (503, with Retry-After), which a client tries again, rather than refusing it for good;
// once it has, a key with an event passes, and a key with none is refused (403).
func TestRelayKnownByDefault(t *testing.T) {
	p := publicImages()
	p.Uploaders = uploadersRelayKnown
	relay := followtest.NewSource()
	relay.Store(signed(t, alice, 1, -time.Hour))
	relay.Fail(errors.New("the relay is starting"))
	f := newFixtureOf(t, spec{name: "photos", hosts: []string{host}, profile: p, relay: relay})
	f.start()
	wait := f.clock.waitFor(t)

	early := f.upload(alice, photo(t, 31))
	wantRefusal(t, early, http.StatusServiceUnavailable, nostr.CodeError, "")
	if seconds, err := strconv.Atoi(early.Header.Get("Retry-After")); err != nil || seconds <= 0 {
		t.Errorf("Retry-After %q, want a wait in seconds", early.Header.Get("Retry-After"))
	}

	f.clock.Advance(wait)
	select {
	case <-f.only().site.authors.ready():
	case <-time.After(10 * time.Second):
		t.Fatal("the namespace never read its relay's stored events")
	}
	if answer := f.upload(alice, photo(t, 32)); answer.StatusCode != http.StatusCreated {
		t.Fatalf("an author's upload answered %d (%q), want 201", answer.StatusCode, answer.Header.Get("X-Reason"))
	}
	wantRefusal(t, f.upload(bob, photo(t, 33)), http.StatusForbidden, nostr.CodeRestricted, "")
}

// TestRelayKnownUploadersNeedAKeySource: relayKnown uploaders are refused for a namespace with neither its relay nor
// known keys of its own, which nothing could know a key from.
func TestRelayKnownUploadersNeedAKeySource(t *testing.T) {
	if _, err := uploadersRelayKnown.build(nil); !errors.Is(err, noKnownKeys) {
		t.Errorf("relayKnown uploaders with no keys known built with %v, want %q", err, noKnownKeys)
	}
}

// TestReadProfileChecksTheUploaders: a profile names its uploaders, "any" or "relayKnown"; it gives known keys only
// to relayKnown, which alone asks the relay, and no bound on them below zero.
func TestReadProfileChecksTheUploaders(t *testing.T) {
	const rules = `"v": 1, "rules": {"types": ["application/octet-stream"], "maxBytes": 4096}`
	tests := []struct {
		name    string
		fields  string
		path    string
		problem strict.Problem
	}{
		{"no uploaders", ``, "$.uploaders", noUploaders},
		{"uploaders it doesn't take", `, "uploaders": "allowlist"`, "$.uploaders", badUploaders},
		{"known keys for anyone", `, "uploaders": "any", "known": {"for": "30d"}`, "$.known", knownForOthers},
		{"a bound below zero", `, "uploaders": "relayKnown", "known": {"maxKeys": -1}`, "$.known.maxKeys",
			belowZero},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			path := filepath.Join(t.TempDir(), "profile.json")
			writeSeeded(t, "FuzzReadProfile", path, `{`+rules+tc.fields+`}`)
			_, err := readProfile(path)
			var refusals strict.Errors
			if !errors.As(err, &refusals) || len(refusals) != 1 || refusals[0].Path != tc.path ||
				refusals[0].Problem != tc.problem {
				t.Fatalf("readProfile = %v, want %q at %s", err, tc.problem, tc.path)
			}
		})
	}
	path := filepath.Join(t.TempDir(), "profile.json")
	writeSeeded(t, "FuzzReadProfile", path,
		`{`+rules+`, "uploaders": "relayKnown", "known": {"kinds": [0, 1], "for": "30d", "maxKeys": 10}}`)
	if _, err := readProfile(path); err != nil {
		t.Errorf("readProfile refused relayKnown's known keys: %v", err)
	}
}
