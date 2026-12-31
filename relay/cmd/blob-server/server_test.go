package main

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/netip"
	"slices"
	"strconv"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/blobauth"
	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
)

// The answer a cache may keep for a year: a blob at one of its own URLs.
const yearLong = "public, max-age=31536000, immutable"

// TestServesABlobItHolds: GET and HEAD answer with the blob's bytes and its stored type, ranges and conditions as
// HTTP gives them, and a year-long cache only at one of the blob's own URLs, which a purge drops.
func TestServesABlobItHolds(t *testing.T) {
	f := newFixture(t, publicImages())
	data := photo(t, 1)
	hash := f.only().hold(t, data, "image/jpeg", alice.PublicKey(), nil)
	tests := []struct {
		name    string
		r       *http.Request
		status  int
		body    []byte
		cache   string
		headers []string // further headers the answer gives, in pairs
	}{
		{"at its URL with its extension", request(http.MethodGet, "/"+hash+".jpg", nil), http.StatusOK, data,
			yearLong, []string{"Accept-Ranges", "bytes", "ETag", `"` + hash + `"`}},
		{"at its URL without one", request(http.MethodGet, "/"+hash, nil), http.StatusOK, data, yearLong, nil},
		{"at another extension", request(http.MethodGet, "/"+hash+".png", nil), http.StatusOK, data, "no-store",
			nil},
		{"with a query", request(http.MethodGet, "/"+hash+".jpg?size=small", nil), http.StatusOK, data,
			"no-store", nil},
		{"by its head", request(http.MethodHead, "/"+hash+".jpg", nil), http.StatusOK, nil, yearLong,
			[]string{"Content-Length", strconv.Itoa(len(data))}},
		{"a range of it", request(http.MethodGet, "/"+hash+".jpg", nil, "Range", "bytes=0-9"),
			http.StatusPartialContent, data[:10], yearLong,
			[]string{"Content-Range", "bytes 0-9/" + strconv.Itoa(len(data))}},
		{"a copy the client has", request(http.MethodGet, "/"+hash+".jpg", nil, "If-None-Match", `"`+hash+`"`),
			http.StatusNotModified, nil, yearLong, nil},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			answer := f.do(tc.r)
			if answer.StatusCode != tc.status {
				t.Fatalf("status %d, want %d", answer.StatusCode, tc.status)
			}
			if got := readBody(t, answer); !bytes.Equal(got, tc.body) {
				t.Errorf("body of %d bytes, want %d", len(got), len(tc.body))
			}
			want := append([]string{"Content-Type", "image/jpeg", "X-Content-Type-Options", "nosniff",
				"Cache-Control", tc.cache}, tc.headers...)
			if tc.status == http.StatusNotModified {
				want = append([]string{"Cache-Control", tc.cache}, tc.headers...)
			}
			for i := 0; i+1 < len(want); i += 2 {
				if got := answer.Header.Get(want[i]); got != want[i+1] {
					t.Errorf("%s: %q, want %q", want[i], got, want[i+1])
				}
			}
		})
	}
}

// TestServesNoBlobItDoesntHold: a hash it holds no blob of, a hash in capitals, a path that isn't a blob's, and a
// range past the blob's end are answered with no blob, and nothing a cache keeps.
func TestServesNoBlobItDoesntHold(t *testing.T) {
	f := newFixture(t, publicImages())
	data := photo(t, 1)
	hash := f.only().hold(t, data, "image/jpeg", alice.PublicKey(), nil)
	other := hashOf([]byte("a blob it never took"))
	upper := []byte(hash)
	for i, c := range upper {
		if c >= 'a' && c <= 'f' {
			upper[i] = c - 'a' + 'A'
		}
	}
	tests := []struct {
		name   string
		r      *http.Request
		status int
	}{
		{"a hash it holds no blob of", request(http.MethodGet, "/"+other+".jpg", nil), http.StatusNotFound},
		{"its head", request(http.MethodHead, "/"+other, nil), http.StatusNotFound},
		{"the hash in capitals", request(http.MethodGet, "/"+string(upper)+".jpg", nil), http.StatusNotFound},
		{"a path that isn't a blob's", request(http.MethodGet, "/favicon.ico", nil), http.StatusNotFound},
		{"the root", request(http.MethodGet, "/", nil), http.StatusNotFound},
		{"a range past its end", request(http.MethodGet, "/"+hash+".jpg", nil, "Range", "bytes=99999-"),
			http.StatusRequestedRangeNotSatisfiable},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			answer := f.do(tc.r)
			if answer.StatusCode != tc.status {
				t.Fatalf("status %d, want %d", answer.StatusCode, tc.status)
			}
			if got := answer.Header.Get("Cache-Control"); got == yearLong {
				t.Errorf("Cache-Control %q on an answer with no blob", got)
			}
		})
	}
}

// TestServesABlobAsTheTypeItStored: GET and HEAD give a blob's stored type as its Content-Type, whatever extension
// the request names, and X-Content-Type-Options: nosniff, so no browser reads its bytes as another type: a photo as
// the JPEG its checks found, and sealed bytes, which no check reads, as application/octet-stream, even when they'd
// read as a page.
func TestServesABlobAsTheTypeItStored(t *testing.T) {
	f := newFixtureOf(t, spec{name: "photos", hosts: []string{host}, profile: publicImages()},
		spec{name: "sealed", hosts: []string{otherHost}, profile: sealedTransit()})
	jpegHash := f.spaces[0].hold(t, photo(t, 5), "image/jpeg", alice.PublicKey(), nil)
	page := []byte("<html><script>sealed bytes that read as a page</script></html>")
	sealedHash := f.spaces[1].hold(t, page, "application/octet-stream", alice.PublicKey(), nil)
	tests := []struct {
		name string
		host string
		path string
		want string
	}{
		{"a photo", host, "/" + jpegHash + ".jpg", "image/jpeg"},
		{"a photo named as a page", host, "/" + jpegHash + ".html", "image/jpeg"},
		{"sealed bytes", otherHost, "/" + sealedHash, "application/octet-stream"},
		{"sealed bytes named as a photo", otherHost, "/" + sealedHash + ".jpg", "application/octet-stream"},
		{"sealed bytes named as a page", otherHost, "/" + sealedHash + ".html", "application/octet-stream"},
	}
	for _, tc := range tests {
		for _, method := range []string{http.MethodGet, http.MethodHead} {
			t.Run(tc.name+" by "+method, func(t *testing.T) {
				r := request(method, tc.path, nil)
				r.Host = tc.host
				answer := f.do(r)
				if answer.StatusCode != http.StatusOK {
					t.Fatalf("status %d, want 200", answer.StatusCode)
				}
				if got := answer.Header.Get("Content-Type"); got != tc.want {
					t.Errorf("Content-Type %q, want %q", got, tc.want)
				}
				if got := answer.Header.Get("X-Content-Type-Options"); got != "nosniff" {
					t.Errorf("X-Content-Type-Options %q, want nosniff", got)
				}
			})
		}
	}
}

// TestAnswersCORS: each route answers OPTIONS with its methods, as BUD-01 asks, and a method it doesn't take with
// 405 and the methods it does.
func TestAnswersCORS(t *testing.T) {
	f := newFixture(t, publicImages())
	hash := hashOf([]byte("any blob"))
	tests := []struct {
		name    string
		target  string
		methods string
	}{
		{"a blob", "/" + hash + ".jpg", "GET, HEAD, DELETE, OPTIONS"},
		{"a blob it holds no copy of", "/" + hash, "GET, HEAD, DELETE, OPTIONS"},
		{"uploads", "/upload", "HEAD, PUT, OPTIONS"},
		{"a key's list", "/list/" + alice.PublicKey(), "GET, OPTIONS"},
		{"reports", "/report", "PUT, OPTIONS"},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			answer := f.do(request(http.MethodOptions, tc.target, nil, "Origin", "https://app.example.net",
				"Access-Control-Request-Method", "PUT"))
			if answer.StatusCode != http.StatusNoContent {
				t.Fatalf("OPTIONS status %d, want 204", answer.StatusCode)
			}
			want := []string{"Allow", tc.methods, "Access-Control-Allow-Methods", tc.methods,
				"Access-Control-Allow-Headers", "Authorization, *", "Access-Control-Max-Age", "86400"}
			for i := 0; i < len(want); i += 2 {
				if got := answer.Header.Get(want[i]); got != want[i+1] {
					t.Errorf("%s: %q, want %q", want[i], got, want[i+1])
				}
			}
			refused := f.do(request(http.MethodPost, tc.target, []byte("x")))
			wantRefusal(t, refused, http.StatusMethodNotAllowed, nostr.CodeInvalid, "")
			if got := refused.Header.Get("Allow"); got != tc.methods {
				t.Errorf("405's Allow: %q, want %q", got, tc.methods)
			}
		})
	}
}

// TestUploadStoresABlobOnce: an upload keeps a new blob and answers 201 with its descriptor; the same bytes from
// another key add an owner and answer 200, keeping one copy.
func TestUploadStoresABlobOnce(t *testing.T) {
	f := newFixture(t, publicImages())
	f.start()
	data := photo(t, 2)
	hash := hashOf(data)
	answer := f.upload(alice, data)
	if answer.StatusCode != http.StatusCreated {
		t.Fatalf("a new blob's upload answered %d (%q), want 201", answer.StatusCode, answer.Header.Get("X-Reason"))
	}
	want := bloblife.Descriptor{URL: "https://" + host + "/" + hash + ".jpg", SHA256: hash, Size: int64(len(data)),
		Type: "image/jpeg", Uploaded: start.Unix()}
	if got := descriptorOf(t, answer); got != want {
		t.Errorf("descriptor %+v, want %+v", got, want)
	}
	f.only().site.safety.wait()
	f.clock.Advance(time.Hour)
	again := f.upload(bob, data)
	if again.StatusCode != http.StatusOK {
		t.Fatalf("a known blob's upload answered %d (%q), want 200", again.StatusCode, again.Header.Get("X-Reason"))
	}
	if got := descriptorOf(t, again); got != want {
		t.Errorf("descriptor %+v, want the first upload's %+v", got, want)
	}
	record := f.only().index.Record(hash)
	owners := []string{alice.PublicKey(), bob.PublicKey()}
	slices.Sort(owners)
	if !slices.Equal(record.Owners, owners) {
		t.Errorf("owners %v, want both uploaders", record.Owners)
	}
	if !f.only().holds(hash) {
		t.Error("the store doesn't hold the blob")
	}
}

// TestUploadRefuses: an upload the server doesn't take is refused before its bytes are kept, each with its status
// and its X-Reason, and the store keeps nothing of it.
func TestUploadRefuses(t *testing.T) {
	data := photo(t, 3)
	hash := hashOf(data)
	other := hashOf([]byte("another blob"))
	auth := func(f *fixture, hashes ...string) string {
		return authorization(t, alice, blobauth.VerbUpload, f.clock.Now(), nil, hashes...)
	}
	tests := []struct {
		name   string
		r      func(f *fixture) *http.Request
		status int
		code   nostr.Code
		rule   string
	}{
		{"no X-SHA-256", func(f *fixture) *http.Request {
			return request(http.MethodPut, "/upload", data, "Authorization", auth(f, hash))
		}, http.StatusBadRequest, nostr.CodeInvalid, ""},
		{"X-SHA-256 of other bytes", func(f *fixture) *http.Request {
			return request(http.MethodPut, "/upload", data, "X-SHA-256", other, "Authorization", auth(f, other))
		}, http.StatusConflict, nostr.CodeInvalid, "blob.hash.auth"},
		{"an authorization for another blob", func(f *fixture) *http.Request {
			return request(http.MethodPut, "/upload", data, "X-SHA-256", hash, "Authorization", auth(f, other))
		}, http.StatusUnauthorized, nostr.CodeCredentialRequired, ""},
		{"no authorization", func(*fixture) *http.Request {
			return request(http.MethodPut, "/upload", data, "X-SHA-256", hash)
		}, http.StatusUnauthorized, nostr.CodeCredentialRequired, ""},
		{"no length", func(f *fixture) *http.Request {
			r := request(http.MethodPut, "/upload", data, "X-SHA-256", hash, "Authorization", auth(f, hash))
			r.ContentLength = -1
			return r
		}, http.StatusLengthRequired, nostr.CodeInvalid, ""},
		{"more bytes than the namespace takes", func(f *fixture) *http.Request {
			big := make([]byte, 1<<20+1)
			return request(http.MethodPut, "/upload", big, "X-SHA-256", hashOf(big), "Authorization",
				auth(f, hashOf(big)))
		}, http.StatusRequestEntityTooLarge, nostr.CodeInvalid, "blob.size"},
		{"bytes that aren't an image", func(f *fixture) *http.Request {
			text := []byte("a page, not a photo")
			return request(http.MethodPut, "/upload", text, "X-SHA-256", hashOf(text), "Authorization",
				auth(f, hashOf(text)))
		}, http.StatusUnsupportedMediaType, nostr.CodeInvalid, "blob.type"},
		{"a banned hash", func(f *fixture) *http.Request {
			f.ban(bans.Entry{Subject: bans.Hash, Value: hash, Why: "blob.blocked", Ticket: "case-1", At: start})
			return request(http.MethodPut, "/upload", data, "X-SHA-256", hash, "Authorization", auth(f, hash))
		}, http.StatusForbidden, nostr.CodeBlocked, "blob.banned"},
		{"a banned key", func(f *fixture) *http.Request {
			f.ban(bans.Entry{Subject: bans.Key, Value: alice.PublicKey(), Why: "spam", Ticket: "case-2", At: start})
			return request(http.MethodPut, "/upload", data, "X-SHA-256", hash, "Authorization", auth(f, hash))
		}, http.StatusForbidden, nostr.CodeBlocked, "blob.key.banned"},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			f := newFixture(t, publicImages())
			wantRefusal(t, f.do(tc.r(f)), tc.status, tc.code, tc.rule)
			if f.only().holds(hash) {
				t.Error("the store holds the blob after a refusal")
			}
		})
	}
}

// TestUploadTakesAnAuthorizationOnce: an authorization that carried out an upload doesn't carry out another.
func TestUploadTakesAnAuthorizationOnce(t *testing.T) {
	f := newFixture(t, sealedTransit())
	data := []byte("sealed bytes")
	hash := hashOf(data)
	auth := authorization(t, alice, blobauth.VerbUpload, f.clock.Now(), nil, hash)
	first := f.do(request(http.MethodPut, "/upload", data, "X-SHA-256", hash, "Authorization", auth))
	if first.StatusCode != http.StatusCreated {
		t.Fatalf("first upload answered %d, want 201", first.StatusCode)
	}
	again := f.do(request(http.MethodPut, "/upload", data, "X-SHA-256", hash, "Authorization", auth))
	wantRefusal(t, again, http.StatusUnauthorized, nostr.CodeCredentialRequired, "")
}

// TestUploadKeepsToTheQuota: a network past its day's blobs is refused with 429 and how long to wait, before its
// bytes are read.
func TestUploadKeepsToTheQuota(t *testing.T) {
	p := sealedTransit()
	p.Quota.Allowances[0].BlobsPerDay = 1
	f := newFixture(t, p)
	if answer := f.upload(alice, []byte("first")); answer.StatusCode != http.StatusCreated {
		t.Fatalf("first upload answered %d, want 201", answer.StatusCode)
	}
	answer := f.upload(bob, []byte("second"))
	wantRefusal(t, answer, http.StatusTooManyRequests, nostr.CodeRateLimited, "")
	if wait, err := strconv.Atoi(answer.Header.Get("Retry-After")); err != nil || wait <= 0 {
		t.Errorf("Retry-After %q, want a wait in seconds", answer.Header.Get("Retry-After"))
	}
}

// TestUploadKeepsToTheBlobsStored: a namespace stores at most its profile's maxStoredBlobs, whatever their size, so
// the index it keeps in memory stays bounded: one more is refused with 507 before its bytes are read, until a blob
// goes. A profile that gives none takes defaultMaxStoredBlobs.
func TestUploadKeepsToTheBlobsStored(t *testing.T) {
	if got := sealedTransit().quotaConfig().MaxStoredBlobs; got != defaultMaxStoredBlobs {
		t.Errorf("a profile with no maxStoredBlobs caps blobs at %d, want %d", got, defaultMaxStoredBlobs)
	}
	p := sealedTransit()
	p.Quota.MaxStoredBlobs = 1
	f := newFixture(t, p)
	kept := []byte("first")
	if answer := f.upload(alice, kept); answer.StatusCode != http.StatusCreated {
		t.Fatalf("first upload answered %d, want 201", answer.StatusCode)
	}
	wantRefusal(t, f.upload(bob, []byte("second")), http.StatusInsufficientStorage, nostr.CodeError, "")
	removed := f.do(request(http.MethodDelete, "/"+hashOf(kept), nil, "Authorization",
		authorization(t, alice, blobauth.VerbDelete, f.clock.Now(), nil, hashOf(kept))))
	if removed.StatusCode != http.StatusNoContent {
		t.Fatalf("deleting the first answered %d, want 204", removed.StatusCode)
	}
	if answer := f.upload(bob, []byte("second")); answer.StatusCode != http.StatusCreated {
		t.Errorf("an upload once the first is gone answered %d, want 201", answer.StatusCode)
	}
}

// TestUploadCountsAProxysClient: behind a trusted proxy, the quota counts the network its header gives, so two
// clients behind it don't share an allowance; a client's own header, from a connection that isn't the proxy's,
// changes nothing.
func TestUploadCountsAProxysClient(t *testing.T) {
	p := sealedTransit()
	p.Quota.Allowances[0].BlobsPerDay = 1
	f := newFixture(t, p)
	f.serve(proxy{from: []netip.Prefix{netip.MustParsePrefix("198.51.100.0/24")}, header: "X-Client-Address"})
	viaProxy := func(data []byte, client string) *http.Request {
		r := request(http.MethodPut, "/upload", data, "X-SHA-256", hashOf(data), "X-Client-Address", client,
			"Authorization", authorization(t, alice, blobauth.VerbUpload, f.clock.Now(), nil, hashOf(data)))
		r.RemoteAddr = "198.51.100.7:52000"
		return r
	}
	for i, client := range []string{"203.0.113.9", "2001:db8:1::5"} {
		if answer := f.do(viaProxy([]byte("from "+client), client)); answer.StatusCode != http.StatusCreated {
			t.Fatalf("client %d behind the proxy answered %d, want 201", i, answer.StatusCode)
		}
	}
	direct := request(http.MethodPut, "/upload", []byte("direct one"), "X-SHA-256", hashOf([]byte("direct one")),
		"X-Client-Address", "203.0.113.200", "Authorization",
		authorization(t, alice, blobauth.VerbUpload, f.clock.Now(), nil, hashOf([]byte("direct one"))))
	if answer := f.do(direct); answer.StatusCode != http.StatusCreated {
		t.Fatalf("a direct client's first upload answered %d, want 201", answer.StatusCode)
	}
	again := request(http.MethodPut, "/upload", []byte("direct two"), "X-SHA-256", hashOf([]byte("direct two")),
		"X-Client-Address", "203.0.113.201", "Authorization",
		authorization(t, alice, blobauth.VerbUpload, f.clock.Now(), nil, hashOf([]byte("direct two"))))
	wantRefusal(t, f.do(again), http.StatusTooManyRequests, nostr.CodeRateLimited, "")
}

// TestPreflightAnswersBeforeTheBytes: HEAD /upload answers what an upload of the declared blob would meet, and keeps
// nothing.
func TestPreflightAnswersBeforeTheBytes(t *testing.T) {
	hash := hashOf([]byte("a photo to come"))
	preflight := func(f *fixture, length, mediaType string, auth bool) *http.Request {
		headers := []string{"X-SHA-256", hash, "X-Content-Type", mediaType}
		if length != "" {
			headers = append(headers, "X-Content-Length", length)
		}
		if auth {
			headers = append(headers, "Authorization",
				authorization(t, alice, blobauth.VerbUpload, f.clock.Now(), nil, hash))
		}
		return request(http.MethodHead, "/upload", nil, headers...)
	}
	tests := []struct {
		name   string
		r      func(f *fixture) *http.Request
		status int
		code   nostr.Code
		rule   string
	}{
		{"a JPEG it would take", func(f *fixture) *http.Request {
			return preflight(f, "5000", "image/jpeg", true)
		}, http.StatusOK, "", ""},
		{"no length", func(f *fixture) *http.Request {
			return preflight(f, "", "image/jpeg", true)
		}, http.StatusLengthRequired, nostr.CodeInvalid, ""},
		{"a length that isn't a number", func(f *fixture) *http.Request {
			return preflight(f, "5 kB", "image/jpeg", true)
		}, http.StatusBadRequest, nostr.CodeInvalid, ""},
		{"too large", func(f *fixture) *http.Request {
			return preflight(f, strconv.Itoa(1<<20+1), "image/jpeg", true)
		}, http.StatusRequestEntityTooLarge, nostr.CodeInvalid, "blob.size"},
		{"a type it doesn't take", func(f *fixture) *http.Request {
			return preflight(f, "5000", "image/webp", true)
		}, http.StatusUnsupportedMediaType, nostr.CodeInvalid, "blob.type"},
		{"no authorization", func(f *fixture) *http.Request {
			return preflight(f, "5000", "image/jpeg", false)
		}, http.StatusUnauthorized, nostr.CodeCredentialRequired, ""},
		{"a banned hash", func(f *fixture) *http.Request {
			f.ban(bans.Entry{Subject: bans.Hash, Value: hash, Why: "blob.blocked", Ticket: "case-1", At: start})
			return preflight(f, "5000", "image/jpeg", true)
		}, http.StatusForbidden, nostr.CodeBlocked, "blob.banned"},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			f := newFixture(t, publicImages())
			answer := f.do(tc.r(f))
			if tc.status == http.StatusOK {
				if answer.StatusCode != http.StatusOK || answer.Header.Get("X-Reason") != "" {
					t.Fatalf("status %d, X-Reason %q, want 200 and none", answer.StatusCode,
						answer.Header.Get("X-Reason"))
				}
			} else {
				wantRefusal(t, answer, tc.status, tc.code, tc.rule)
			}
			if f.only().holds(hash) {
				t.Error("the store holds a blob after a preflight")
			}
		})
	}
	t.Run("an authorization used again", func(t *testing.T) {
		f := newFixture(t, publicImages())
		auth := authorization(t, alice, blobauth.VerbUpload, f.clock.Now(), nil, hash)
		for range 2 {
			r := request(http.MethodHead, "/upload", nil, "X-SHA-256", hash, "X-Content-Length", "5000",
				"X-Content-Type", "image/jpeg", "Authorization", auth)
			if answer := f.do(r); answer.StatusCode != http.StatusOK {
				t.Fatalf("a preflight answered %d, want 200: it takes nothing from the authorization",
					answer.StatusCode)
			}
		}
	})
}

// TestDeleteRemovesAnOwner: an owner's DELETE removes that owner; the blob goes, and its copies are purged, once no
// owner is left. Another key's is refused, and a blob it doesn't hold is not found.
func TestDeleteRemovesAnOwner(t *testing.T) {
	f := newFixture(t, publicImages())
	data := photo(t, 4)
	sp := f.only()
	hash := sp.hold(t, data, "image/jpeg", alice.PublicKey(), func(r *bloblife.Record) {
		r.Owners = []string{alice.PublicKey(), bob.PublicKey()}
		slices.Sort(r.Owners)
	})
	remove := func(signer nostrtest.Signer, target string) *http.Response {
		return f.do(request(http.MethodDelete, target, nil, "Authorization",
			authorization(t, signer, blobauth.VerbDelete, f.clock.Now(), nil, hash)))
	}
	stranger := nostrtest.NewSigner("stranger")
	wantRefusal(t, remove(stranger, "/"+hash), http.StatusForbidden, nostr.CodeRestricted, "blob.owner")
	if answer := remove(alice, "/"+hash); answer.StatusCode != http.StatusNoContent {
		t.Fatalf("an owner's delete answered %d, want 204", answer.StatusCode)
	}
	if answer := f.do(request(http.MethodGet, "/"+hash+".jpg", nil)); answer.StatusCode != http.StatusOK {
		t.Fatalf("the blob another owner keeps answered %d, want 200", answer.StatusCode)
	}
	if answer := remove(bob, "/"+hash+".jpg"); answer.StatusCode != http.StatusNoContent {
		t.Fatalf("the last owner's delete answered %d, want 204", answer.StatusCode)
	}
	if answer := f.do(request(http.MethodGet, "/"+hash+".jpg", nil)); answer.StatusCode != http.StatusNotFound {
		t.Errorf("a deleted blob answered %d, want 404", answer.StatusCode)
	}
	if sp.holds(hash) {
		t.Error("the store still holds the blob")
	}
	purged := sp.purger.Purged()
	if len(purged) != 1 || !slices.Contains(purged[0], "https://"+host+"/"+hash+".jpg") {
		t.Errorf("purged %v, want the blob's URLs once", purged)
	}
	f.clock.Advance(time.Second)
	wantRefusal(t, remove(alice, "/"+hash), http.StatusNotFound, nostr.CodeRestricted, "")
}

// TestListGivesAKeysOwnBlobs: GET /list/<pubkey> gives the descriptors of the key's blobs, newest first, a page at a
// time, to that key alone.
func TestListGivesAKeysOwnBlobs(t *testing.T) {
	f := newFixture(t, publicImages())
	sp := f.only()
	var hashes []string
	for i := range 3 {
		hashes = append(hashes, sp.hold(t, photo(t, byte(10+i)), "image/jpeg", alice.PublicKey(),
			func(r *bloblife.Record) { r.Stored = start.Add(time.Duration(i) * time.Hour) }))
	}
	sp.hold(t, photo(t, 20), "image/jpeg", bob.PublicKey(), nil)
	list := func(signer nostrtest.Signer, query string) *http.Response {
		return f.do(request(http.MethodGet, "/list/"+alice.PublicKey()+query, nil, "Authorization",
			authorization(t, signer, blobauth.VerbList, f.clock.Now(), nil)))
	}
	urls := func(answer *http.Response) []string {
		var page []bloblife.Descriptor
		if err := json.Unmarshal(readBody(t, answer), &page); err != nil {
			t.Fatalf("the list isn't descriptors: %v", err)
		}
		var got []string
		for _, d := range page {
			got = append(got, d.SHA256)
		}
		return got
	}
	answer := list(alice, "")
	if answer.StatusCode != http.StatusOK || answer.Header.Get("Cache-Control") != "no-store" {
		t.Fatalf("status %d, Cache-Control %q, want 200 and no-store", answer.StatusCode,
			answer.Header.Get("Cache-Control"))
	}
	if got, want := urls(answer), []string{hashes[2], hashes[1], hashes[0]}; !slices.Equal(got, want) {
		t.Errorf("list %v, want %v", got, want)
	}
	if got, want := urls(list(alice, "?limit=1")), []string{hashes[2]}; !slices.Equal(got, want) {
		t.Errorf("a page of one: %v, want %v", got, want)
	}
	if got, want := urls(list(alice, "?cursor="+hashes[2]+"&limit=5")), []string{hashes[1], hashes[0]}; !slices.Equal(
		got, want) {
		t.Errorf("the page after the cursor: %v, want %v", got, want)
	}
	wantRefusal(t, list(bob, ""), http.StatusForbidden, nostr.CodeRestricted, "")
	wantRefusal(t, f.do(request(http.MethodGet, "/list/"+alice.PublicKey(), nil)), http.StatusUnauthorized,
		nostr.CodeCredentialRequired, "")
	wantRefusal(t, list(alice, "?limit=many"), http.StatusBadRequest, nostr.CodeInvalid, "")
	wantRefusal(t, f.do(request(http.MethodGet, "/list/not-a-key", nil)), http.StatusBadRequest, nostr.CodeInvalid, "")
}

// TestAListReadsTheKeysOwnBlobsAlone: a key's list costs what the key's own blobs do, however many blobs other keys
// keep in the namespace. Any key may ask for its own list, and a key costs nothing to make, so a list that read every
// record the index holds would let anyone have the server copy the whole index, while every upload waits for it, as
// often as they ask.
func TestAListReadsTheKeysOwnBlobsAlone(t *testing.T) {
	const others = 256
	allocations := func(othersBlobs int) float64 {
		f := newFixture(t, sealedTransit())
		sp := f.only()
		sp.hold(t, []byte("alice's own blob"), "application/octet-stream", alice.PublicKey(), nil)
		for i := range othersBlobs {
			hash := hashOf([]byte("bob's blob " + strconv.Itoa(i)))
			record := bloblife.Record{Blob: contract.BlobRef{Hash: hash, Type: "application/octet-stream", Size: 12},
				Owners: []string{bob.PublicKey()}, Stored: start, LastUploaded: start, Safety: contract.SafetyClean}
			if _, _, err := sp.index.Update(hash, func(bloblife.Record) (bloblife.Record, bloblife.Effects, error) {
				return record, bloblife.Effects{}, nil
			}); err != nil {
				t.Fatal(err)
			}
		}
		header := authorization(t, alice, blobauth.VerbList, f.clock.Now(), nil)
		// A hundred runs: under the race detector, a sync.Pool drops some of what it's given, so one list's count
		// varies by tens of allocations, and the mean of ten by as much as the bound below.
		return testing.AllocsPerRun(100, func() {
			answer := f.do(request(http.MethodGet, "/list/"+alice.PublicKey(), nil, "Authorization", header))
			if answer.StatusCode != http.StatusOK {
				t.Fatalf("the list answered %d, want 200", answer.StatusCode)
			}
		})
	}
	alone, among := allocations(0), allocations(others)
	if among-alone > others/4 {
		t.Errorf("a key's list among %d blobs of another key's made %.0f allocations, %.0f more than alone: it reads "+
			"every record the index holds", others, among, among-alone)
	}
}

// TestReportDraftsATicket: a signed report of a blob the server holds is handed to the moderators as a ticket draft;
// one that isn't a report is refused; and a namespace that takes no reports has no such route.
func TestReportDraftsATicket(t *testing.T) {
	f := newFixture(t, publicImages())
	sp := f.only()
	hash := sp.hold(t, photo(t, 5), "image/jpeg", alice.PublicKey(), nil)
	report, err := bob.Sign(context.Background(), nostr.Event{CreatedAt: start.Unix(), Kind: 1984,
		Tags: [][]string{{"x", hash, "nudity"}}, Content: "words the server never keeps"})
	if err != nil {
		t.Fatal(err)
	}
	raw, err := json.Marshal(report)
	if err != nil {
		t.Fatal(err)
	}
	if answer := f.do(request(http.MethodPut, "/report", raw)); answer.StatusCode != http.StatusNoContent {
		t.Fatalf("a report answered %d (%q), want 204", answer.StatusCode, answer.Header.Get("X-Reason"))
	}
	entries, err := sp.drafts.List()
	if err != nil {
		t.Fatal(err)
	}
	if len(entries) != 1 || entries[0].Draft.Subject != (contract.Ref{Type: contract.RefBlob, Value: hash}) {
		t.Fatalf("drafts %+v, want one about the blob", entries)
	}
	wantRefusal(t, f.do(request(http.MethodPut, "/report", []byte(`{"kind":1984}`))), http.StatusBadRequest,
		nostr.CodeInvalid, "blob.report")
	sealed := newFixture(t, sealedTransit())
	if answer := sealed.do(request(http.MethodPut, "/report", raw)); answer.StatusCode != http.StatusNotFound {
		t.Errorf("a namespace that takes no reports answered %d, want 404", answer.StatusCode)
	}
}
