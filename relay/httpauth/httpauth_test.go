package httpauth_test

import (
	"context"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"math"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/httpauth"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// The request the credentials below are for, checked at one time with a window that differs on either side.
const (
	sampleURL = "https://files.example.com/upload?name=a.jpg&size=2"
	checkedAt = 1700000000
)

var (
	sampleBody = []byte(`{"name":"a.jpg"}`)
	window     = httpauth.Window{Before: 60 * time.Second, After: 10 * time.Second}
	now        = time.Unix(checkedAt, 0)
)

// hashOf is the SHA-256 of body in lowercase hex, as a payload tag gives it.
func hashOf(body []byte) string {
	sum := sha256.Sum256(body)
	return hex.EncodeToString(sum[:])
}

// credential is a NIP-98 event for a PUT of the sample body to the sample URL at the time of the check, changed by
// edit, then signed by signer.
func credential(t *testing.T, signer nostrtest.Signer, edit func(*nostr.Event)) nostr.Event {
	t.Helper()
	event := nostr.Event{CreatedAt: checkedAt, Kind: httpauth.Kind, Tags: [][]string{
		{"u", sampleURL}, {"method", "PUT"}, {"payload", hashOf(sampleBody)},
	}}
	if edit != nil {
		edit(&event)
	}
	signed, err := signer.Sign(context.Background(), event)
	if err != nil {
		t.Fatalf("Sign: %v", err)
	}
	return signed
}

// header is the Authorization header that carries event, as NIP-98 writes it.
func header(t *testing.T, event nostr.Event) string {
	t.Helper()
	raw, err := json.Marshal(event)
	if err != nil {
		t.Fatalf("json.Marshal: %v", err)
	}
	return "Nostr " + base64.StdEncoding.EncodeToString(raw)
}

func TestVerifyAccepts(t *testing.T) {
	alice := nostrtest.NewSigner("alice")
	put := httpauth.Request{Method: "PUT", URL: sampleURL, Body: sampleBody}
	get := httpauth.Request{Method: "GET", URL: sampleURL}
	getCredential := func(edit func(*nostr.Event)) func(*nostr.Event) {
		return func(e *nostr.Event) {
			e.Tags = [][]string{{"u", sampleURL}, {"method", "GET"}}
			if edit != nil {
				edit(e)
			}
		}
	}
	tests := []struct {
		name    string
		header  string
		request httpauth.Request
	}{
		{"a PUT with its body's hash", header(t, credential(t, alice, nil)), put},
		{"a GET with no body and no payload", header(t, credential(t, alice, getCredential(nil))), get},
		{"a GET whose payload is the empty body's hash",
			header(t, credential(t, alice, getCredential(func(e *nostr.Event) {
				e.Tags = append(e.Tags, []string{"payload", hashOf(nil)})
			}))), get},
		{"the scheme in another case", "nostr" + strings.TrimPrefix(header(t, credential(t, alice, nil)), "Nostr"),
			put},
		{"the scheme in capitals", "NOSTR" + strings.TrimPrefix(header(t, credential(t, alice, nil)), "Nostr"),
			put},
		{"spaces after the scheme", strings.Replace(header(t, credential(t, alice, nil)), " ", "   ", 1), put},
		{"made at the window's start", header(t, credential(t, alice, func(e *nostr.Event) {
			e.CreatedAt = checkedAt - 60
		})), put},
		{"made at the window's end", header(t, credential(t, alice, func(e *nostr.Event) {
			e.CreatedAt = checkedAt + 10
		})), put},
		{"content and other tags", header(t, credential(t, alice, func(e *nostr.Event) {
			e.Content = "a note"
			e.Tags = append(e.Tags, []string{"t", "x"})
		})), put},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzVerify", []byte(test.header))
			event, err := httpauth.Verify(test.header, test.request, window, now)
			if err != nil {
				t.Fatalf("Verify: %v", err)
			}
			if event.PubKey != alice.PublicKey() {
				t.Errorf("PubKey: got %s, want alice's", event.PubKey)
			}
		})
	}
}

func TestVerifyRefuses(t *testing.T) {
	alice := nostrtest.NewSigner("alice")
	put := httpauth.Request{Method: "PUT", URL: sampleURL, Body: sampleBody}
	valid := credential(t, alice, nil)
	encoded := strings.TrimPrefix(header(t, valid), "Nostr ")
	changed := func(edit func(*nostr.Event)) string { return header(t, credential(t, alice, edit)) }
	withTags := func(tags ...[]string) string {
		return changed(func(e *nostr.Event) { e.Tags = tags })
	}
	signedThenChanged := valid
	signedThenChanged.Content = "changed after signing"
	resignedByID := credential(t, nostrtest.NewSigner("bob"), nil)
	resignedByID.PubKey = alice.PublicKey()
	resignedByID.ID = resignedByID.ComputeID()
	// The re-review's header: duplicate keys under 127 objects whose keys are 65 accented letters, each of whose
	// refusals strict wrote whole at about 50 KB.
	longKey := strings.Repeat("é", 65)
	deepDuplicates := strings.Repeat(`{"`+longKey+`":`, 127) + `{"a":1` + strings.Repeat(`,"a":1`, 1000) + "}" +
		strings.Repeat("}", 127)
	unnamedTags := `{"kind":27235,"tags":[[]` + strings.Repeat(",[]", 9_999) + "]}"
	encode := func(raw string) string { return "Nostr " + base64.StdEncoding.EncodeToString([]byte(raw)) }
	// However many rules a credential breaks, its refusal's text is bounded: MaximumRefusals refusals and
	// TooManyRefusals, each a path within LongestPath bytes, with its problem and the separators in 64 more.
	const longestRefusal = (strict.MaximumRefusals + 1) * (strict.LongestPath + 64)
	tests := []struct {
		name    string
		header  string
		request httpauth.Request
		want    error
	}{
		{"no header", "", put, httpauth.NoCredential},
		{"another scheme", "Bearer " + encoded, put, httpauth.NoCredential},
		{"the scheme alone", "Nostr", put, httpauth.NoCredential},
		{"the scheme and a space", "Nostr ", put, httpauth.NoCredential},
		{"no space after the scheme", "Nostr" + encoded, put, httpauth.NoCredential},
		{"a long s, which Unicode folds to s", "No\u017Ftr " + encoded, put, httpauth.NoCredential},
		{"not base64", "Nostr {}", put, httpauth.NotBase64},
		{"base64 without its padding", "Nostr " + base64.RawStdEncoding.EncodeToString([]byte(`{"a":1}`)), put,
			httpauth.NotBase64},
		{"base64 with a line break", "Nostr " + encoded[:8] + "\n" + encoded[8:], put, httpauth.NotBase64},
		{"base64 of no event", "Nostr " + base64.StdEncoding.EncodeToString([]byte(`{"kind":27235}`)), put,
			httpauth.NotAnEvent},
		{"base64 of text", "Nostr " + base64.StdEncoding.EncodeToString([]byte("hello")), put, httpauth.NotAnEvent},
		{"duplicate keys deep under long accented keys", encode(deepDuplicates), put, httpauth.NotAnEvent},
		{"10,000 tags with no name", encode(unnamedTags), put, httpauth.NotAnEvent},
		{"another kind", changed(func(e *nostr.Event) { e.Kind = 27234 }), put, httpauth.WrongKind},
		{"made before the window", changed(func(e *nostr.Event) { e.CreatedAt = checkedAt - 61 }), put,
			httpauth.OutsideWindow},
		{"made after the window", changed(func(e *nostr.Event) { e.CreatedAt = checkedAt + 11 }), put,
			httpauth.OutsideWindow},
		{"no u", withTags([]string{"method", "PUT"}, []string{"payload", hashOf(sampleBody)}), put,
			httpauth.WrongURL},
		{"another host", header(t, valid), httpauth.Request{Method: "PUT",
			URL: strings.Replace(sampleURL, "files.example.com", "files.example.org", 1), Body: sampleBody},
			httpauth.WrongURL},
		{"another query", header(t, valid), httpauth.Request{Method: "PUT",
			URL: strings.TrimSuffix(sampleURL, "&size=2"), Body: sampleBody}, httpauth.WrongURL},
		{"two u tags, both the URL", withTags([]string{"u", sampleURL}, []string{"u", sampleURL},
			[]string{"method", "PUT"}, []string{"payload", hashOf(sampleBody)}), put, httpauth.WrongURL},
		{"another method", header(t, valid), httpauth.Request{Method: "POST", URL: sampleURL, Body: sampleBody},
			httpauth.WrongMethod},
		{"the method in another case", changed(func(e *nostr.Event) { e.Tags[1][1] = "put" }), put,
			httpauth.WrongMethod},
		{"no method", withTags([]string{"u", sampleURL}, []string{"payload", hashOf(sampleBody)}), put,
			httpauth.WrongMethod},
		{"a body and no payload", withTags([]string{"u", sampleURL}, []string{"method", "PUT"}), put,
			httpauth.WrongPayload},
		{"another body", header(t, valid), httpauth.Request{Method: "PUT", URL: sampleURL, Body: []byte("{}")},
			httpauth.WrongPayload},
		{"the payload in capitals", changed(func(e *nostr.Event) { e.Tags[2][1] = strings.ToUpper(e.Tags[2][1]) }),
			put, httpauth.WrongPayload},
		{"a payload and no body", header(t, valid), httpauth.Request{Method: "PUT", URL: sampleURL},
			httpauth.WrongPayload},
		{"two payload tags", changed(func(e *nostr.Event) { e.Tags = append(e.Tags, e.Tags[2]) }), put,
			httpauth.WrongPayload},
		{"changed after signing", header(t, signedThenChanged), put, nostr.WrongID},
		{"another key's signature", header(t, resignedByID), put, nostr.BadSignature},
		{"another kind and another key's signature: the kind first",
			header(t, func() nostr.Event { e := resignedByID; e.Kind = 1; e.ID = e.ComputeID(); return e }()), put,
			httpauth.WrongKind},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzVerify", []byte(test.header))
			event, err := httpauth.Verify(test.header, test.request, window, now)
			if !errors.Is(err, test.want) {
				t.Errorf("Verify: got %.200v, want %v", err, test.want)
			}
			if err != nil && len(err.Error()) > longestRefusal {
				t.Errorf("Verify: a refusal of %d bytes; want at most %d", len(err.Error()), longestRefusal)
			}
			if event.ID != "" {
				t.Errorf("Verify returned an event with its refusal")
			}
		})
	}
}

// TestACredentialPassesUntilItsWindowEnds: Ends is the first instant a credential no longer passes, whenever in the
// window it was made and however long the window is, so a server that remembers one until then refuses each copy of it
// that Verify would pass.
func TestACredentialPassesUntilItsWindowEnds(t *testing.T) {
	alice := nostrtest.NewSigner("alice")
	put := httpauth.Request{Method: "PUT", URL: sampleURL, Body: sampleBody}
	for _, test := range []struct {
		name   string
		made   int64
		window httpauth.Window
	}{
		{"made at the time of the check", checkedAt, window},
		{"made at the window's start", checkedAt - 60, window},
		{"made at the window's end", checkedAt + 10, window},
		{"a window of no time before the check", checkedAt, httpauth.Window{}},
		{"the longest window", checkedAt, httpauth.Window{Before: math.MaxInt64}},
	} {
		t.Run(test.name, func(t *testing.T) {
			event := credential(t, alice, func(e *nostr.Event) { e.CreatedAt = test.made })
			ends := test.window.Ends(event)
			if _, err := httpauth.Verify(header(t, event), put, test.window, ends.Add(-1)); err != nil {
				t.Errorf("Verify, an instant before the credential's window ends: %v", err)
			}
			if _, err := httpauth.Verify(header(t, event), put, test.window, ends); err != httpauth.OutsideWindow {
				t.Errorf("Verify as the credential's window ends: %v, want OutsideWindow", err)
			}
		})
	}
}

// A credential nested deeper than strict reads is refused where the nesting passes strict's deepest, before anything
// past it is read: a header can't make the check's stack or memory grow with its length.
func TestVerifyStopsAtDeepNesting(t *testing.T) {
	nested := "Nostr " + base64.StdEncoding.EncodeToString([]byte(strings.Repeat("[", 100_000)))
	testkit.CheckSeeds(t, "FuzzVerify", []byte(nested))
	_, err := httpauth.Verify(nested, httpauth.Request{Method: "GET", URL: sampleURL}, window, now)
	var refusals strict.Errors
	if !errors.Is(err, httpauth.NotAnEvent) || !errors.As(err, &refusals) || len(refusals) == 0 {
		t.Fatalf("Verify: got %T, want NotAnEvent with strict's refusals", err)
	}
	last := refusals[len(refusals)-1]
	if want := "$" + strings.Repeat("[0]", 128); last.Problem != strict.TooDeep || last.Path != want {
		t.Errorf("the last refusal: %s at a path of %d characters; want %s at %d", last.Problem, len(last.Path),
			strict.TooDeep, len(want))
	}
}
