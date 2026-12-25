package main

import (
	"errors"
	"maps"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"testing"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/blob"
	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// TestEveryRefusalReadsBackToItsRule: each refusal by a namespace's rules (package blob) or its policy (package
// bloblife) answers with its status and an X-Reason that package nostr reads back: its code, its id as the rule, and
// the server's own words for it before the id, never those of a rule the server has no words for. The ids are
// written out here, as a client knows them.
func TestEveryRefusalReadsBackToItsRule(t *testing.T) {
	tests := []struct {
		err    error
		rule   string
		status int
		code   nostr.Code
	}{
		{blob.Empty, "blob.empty", http.StatusBadRequest, nostr.CodeInvalid},
		{blob.TooLarge, "blob.size", http.StatusRequestEntityTooLarge, nostr.CodeInvalid},
		{blob.WrongType, "blob.type", http.StatusUnsupportedMediaType, nostr.CodeInvalid},
		{blob.Corrupt, "blob.corrupt", http.StatusBadRequest, nostr.CodeInvalid},
		{blob.Trailing, "blob.trailing", http.StatusBadRequest, nostr.CodeInvalid},
		{blob.SideTooLong, "blob.side", http.StatusRequestEntityTooLarge, nostr.CodeInvalid},
		{blob.TooManyPixels, "blob.pixels", http.StatusRequestEntityTooLarge, nostr.CodeInvalid},
		{blob.TooManyScans, "blob.scans", http.StatusBadRequest, nostr.CodeInvalid},
		{blob.WithMetadata, "blob.metadata", http.StatusBadRequest, nostr.CodeInvalid},
		{blob.AuthMismatch, "blob.hash.auth", http.StatusConflict, nostr.CodeInvalid},
		{blob.HeaderMismatch, "blob.hash.header", http.StatusConflict, nostr.CodeInvalid},
		{blob.UnknownHost, "blob.host", http.StatusMisdirectedRequest, nostr.CodeRestricted},
		{bloblife.Banned, "blob.banned", http.StatusForbidden, nostr.CodeBlocked},
		{bloblife.BannedKey, "blob.key.banned", http.StatusForbidden, nostr.CodeBlocked},
		{bloblife.OwnersFull, "blob.owners", http.StatusForbidden, nostr.CodeRestricted},
		{bloblife.NotOwner, "blob.owner", http.StatusForbidden, nostr.CodeRestricted},
		{bloblife.NoReports, "blob.reports", http.StatusNotFound, nostr.CodeRestricted},
		{bloblife.BadReport, "blob.report", http.StatusBadRequest, nostr.CodeInvalid},
		{bloblife.NotHeld, "blob.unknown", http.StatusNotFound, nostr.CodeRestricted},
	}
	for _, tc := range tests {
		t.Run(tc.rule, func(t *testing.T) {
			recorder := httptest.NewRecorder()
			refuse(recorder, refusalIn(serverWords(), tc.err))
			answer := recorder.Result()
			if answer.StatusCode != tc.status {
				t.Errorf("status %d, want %d", answer.StatusCode, tc.status)
			}
			reason := reasonOf(t, answer)
			if reason.Code != tc.code || reason.Rule != tc.rule {
				t.Errorf("X-Reason %q, want code %s and rule %s", answer.Header.Get("X-Reason"), tc.code, tc.rule)
			}
			if reason.Words == otherWords {
				t.Errorf("X-Reason %q has the words of a rule the server has none for", answer.Header.Get("X-Reason"))
			}
		})
	}
}

// TestXReasonGivesTheProfilesWords: a refusal by a rule gives the words the namespace's profile has for its id, and
// the server's own for an id the profile leaves out.
func TestXReasonGivesTheProfilesWords(t *testing.T) {
	p := publicImages()
	p.Words = refusalWords{"blob.type": "only photos are kept here", "blob.banned": "this photo was taken down"}
	f := newFixture(t, p)
	banned := photo(t, 6)
	f.ban(bans.Entry{Subject: bans.Hash, Value: hashOf(banned), Why: "blob.blocked", Ticket: "case-1", At: start})
	tests := []struct {
		name   string
		data   []byte
		reason nostr.Reason
	}{
		{"its words for a type the namespace doesn't take", []byte("a page, not a photo"),
			nostr.Reason{Code: nostr.CodeInvalid, Words: "only photos are kept here", Rule: "blob.type"}},
		{"its words for a banned blob", banned,
			nostr.Reason{Code: nostr.CodeBlocked, Words: "this photo was taken down", Rule: "blob.banned"}},
		{"the server's words for an id it has none for", make([]byte, 1<<20+1),
			nostr.Reason{Code: nostr.CodeInvalid, Words: "the blob is larger than this server takes",
				Rule: "blob.size"}},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			answer := f.upload(alice, tc.data)
			if got := reasonOf(t, answer); got != tc.reason {
				t.Errorf("X-Reason %q, want %q", answer.Header.Get("X-Reason"), tc.reason)
			}
		})
	}
}

// TestReadProfileChecksTheWords: a profile gives words only for the ids of refusals the server gives, and only words
// a client reads as a reason's: one line, not empty, which doesn't end as a rule's brackets do, so they read the same
// with the id after them. Each refusal is at its own path.
func TestReadProfileChecksTheWords(t *testing.T) {
	const fields = `"v": 1, "rules": {"types": ["application/octet-stream"], "maxBytes": 4096}, "uploaders": "any"`
	tests := []struct {
		name    string
		words   string
		path    string
		problem strict.Problem
	}{
		{"an id no refusal of the server has", `{"blob.nothing": "refused"}`, `$.words["blob.nothing"]`,
			unknownRefusal},
		{"no words", `{"blob.size": ""}`, `$.words["blob.size"]`, badWords},
		{"two lines", `{"blob.size": "too large\nfor this server"}`, `$.words["blob.size"]`, badWords},
		{"words that end as a rule's brackets do", `{"blob.size": "too large [blob.type]"}`, `$.words["blob.size"]`,
			badWords},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			path := filepath.Join(t.TempDir(), "profile.json")
			writeSeeded(t, "FuzzReadProfile", path, `{`+fields+`, "words": `+tc.words+`}`)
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
		`{`+fields+`, "words": {"blob.size": "a chunk is 4 MiB at most", "blob.banned": "removed"}}`)
	got, err := readProfile(path)
	if err != nil {
		t.Fatalf("readProfile refused words for two refusals: %v", err)
	}
	if want := (refusalWords{"blob.size": "a chunk is 4 MiB at most", "blob.banned": "removed"}); !maps.Equal(got.Words,
		want) {
		t.Errorf("the profile's words are %v, want %v", got.Words, want)
	}
}
