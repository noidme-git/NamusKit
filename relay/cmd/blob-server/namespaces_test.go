package main

import (
	"errors"
	"net/http"
	"path/filepath"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/blob"
	"github.com/noidme-git/NamusKit/relay/blobauth"
	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/httpserver"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// TestNamespacesByHost: one server for two apps, each on hosts of its own. A request's host alone picks the
// namespace: its store, its rules and its descriptors' URLs; another host's blobs are none of its own; and a host
// no namespace answers on is refused, whatever a header claims.
func TestNamespacesByHost(t *testing.T) {
	const thirdHost = "files-2.example.org"
	f := newFixtureOf(t, spec{name: "photos", hosts: []string{host}, profile: publicImages()},
		spec{name: "sealed", hosts: []string{otherHost, thirdHost}, profile: sealedTransit()})
	photos, sealed := f.spaces[0], f.spaces[1]
	jpeg := photo(t, 1)
	jpegHash := photos.hold(t, jpeg, "image/jpeg", alice.PublicKey(), nil)
	at := func(r *http.Request, name string) *http.Request {
		r.Host = name
		return r
	}
	if answer := f.do(at(request(http.MethodGet, "/"+jpegHash+".jpg", nil), host)); answer.StatusCode != http.StatusOK {
		t.Fatalf("its own host answered %d, want 200", answer.StatusCode)
	}
	if answer := f.do(at(request(http.MethodGet, "/"+jpegHash+".jpg", nil), otherHost)); answer.StatusCode !=
		http.StatusNotFound {
		t.Errorf("another namespace's host answered %d for the blob, want 404", answer.StatusCode)
	}

	sealedBytes := []byte("sealed for its readers")
	hash := hashOf(sealedBytes)
	upload := func(name string, edit func(*nostr.Event)) *http.Response {
		return f.do(at(request(http.MethodPut, "/upload", sealedBytes, "X-SHA-256", hash, "Authorization",
			authorization(t, alice, blobauth.VerbUpload, f.clock.Now(), edit, hash)), name))
	}
	wantRefusal(t, upload(host, nil), http.StatusUnsupportedMediaType, nostr.CodeInvalid, "blob.type")
	serverTag := func(name string) func(*nostr.Event) {
		return func(e *nostr.Event) { e.Tags = append(e.Tags, []string{"server", name}) }
	}
	wantRefusal(t, upload(thirdHost, serverTag(host)), http.StatusUnauthorized, nostr.CodeCredentialRequired, "")
	answer := upload(thirdHost, serverTag(otherHost))
	if answer.StatusCode != http.StatusCreated {
		t.Fatalf("an upload at the sealed namespace's host answered %d (%q), want 201", answer.StatusCode,
			answer.Header.Get("X-Reason"))
	}
	if got, want := descriptorOf(t, answer).URL, "https://"+otherHost+"/"+hash; got != want {
		t.Errorf("descriptor URL %q, want %q: the namespace's first host", got, want)
	}
	if !sealed.holds(hash) || photos.holds(hash) {
		t.Errorf("sealed holds it: %t, photos holds it: %t; want only the sealed namespace's store",
			sealed.holds(hash), photos.holds(hash))
	}
	for _, name := range []string{"MEDIA.example.com", host + ".", host + ":443"} {
		if answer := f.do(at(request(http.MethodGet, "/"+jpegHash+".jpg", nil), name)); answer.StatusCode !=
			http.StatusOK || answer.Header.Get("Cache-Control") != "no-store" {
			t.Errorf("host %q answered %d under %q, want the blob under no-store", name, answer.StatusCode,
				answer.Header.Get("Cache-Control"))
		}
	}
	unknown := at(request(http.MethodGet, "/"+jpegHash+".jpg", nil, "X-Forwarded-Host", host), "other.example.net")
	wantRefusal(t, f.do(unknown), http.StatusMisdirectedRequest, nostr.CodeRestricted, "blob.host")
}

// TestReadConfigChecksTheNamespaces: a configuration's namespaces are checked as package blob checks them, so two
// apps never share a host or a store, and each file a namespace shares with the relay is named.
func TestReadConfigChecksTheNamespaces(t *testing.T) {
	dir := t.TempDir()
	write := func(namespaces string) string {
		path := filepath.Join(dir, "blob-server.json")
		writeSeeded(t, "FuzzReadConfig", path, `{"v": 1, "listen": ":8080", "namespaces": [`+namespaces+`]}`)
		return path
	}
	space := func(name, host, store string) string {
		return `{"name": "` + name + `", "hosts": ["` + host + `"], "store": "` + store +
			`", "profile": "profiles/` + name + `.json", "bans": "/srv/relay/bans", "drafts": "/srv/relay/drafts", ` +
			`"control": "/run/relay/` + name + `.sock"}`
	}
	c, err := readConfig(write(space("photos", host, "/srv/blobs/photos") + "," +
		space("sealed", otherHost, "/srv/blobs/sealed")))
	if err != nil {
		t.Fatalf("two namespaces apart: %v", err)
	}
	if got, want := c.Namespaces[0].Profile, filepath.Join(dir, "profiles", "photos.json"); got != want {
		t.Errorf("profile path %q, want %q, beside the configuration", got, want)
	}
	tests := []struct {
		name       string
		namespaces string
		want       strict.Problem
	}{
		{"a host given twice", space("photos", host, "/srv/blobs/photos") + "," +
			space("sealed", host, "/srv/blobs/sealed"), blob.HostTwice},
		{"a store inside another's", space("photos", host, "/srv/blobs") + "," +
			space("sealed", otherHost, "/srv/blobs/sealed"), blob.StoreShared},
		{"a name given twice", space("photos", host, "/srv/blobs/photos") + "," +
			space("photos", otherHost, "/srv/blobs/sealed"), blob.NameTwice},
		{"no namespaces", "", blob.NoNamespaces},
		{"no ban list", `{"name": "photos", "hosts": ["` + host + `"], "store": "/srv/blobs/photos",
			"profile": "p.json", "drafts": "/srv/relay/drafts", "control": "/run/relay/photos.sock"}`, noFile},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			_, err := readConfig(write(tc.namespaces))
			var refusals strict.Errors
			if !errors.As(err, &refusals) || !hasProblem(refusals, tc.want) {
				t.Fatalf("readConfig = %v, want %q", err, tc.want)
			}
		})
	}
}

// TestReadConfigTakesTheLimits: a configuration's limits bound what one client may hold of the server (package
// httpserver): each it leaves out keeps the server's default, each it gives is the server's, and one of zero, which
// would bound nothing, is refused at its path.
func TestReadConfigTakesTheLimits(t *testing.T) {
	path := filepath.Join(t.TempDir(), "blob-server.json")
	configWith := func(limits string) string {
		return `{"v": 1, "listen": ":8080",` + limits + ` "namespaces": [{"name": "photos", "hosts": ["` + host +
			`"], "store": "/srv/blobs/photos", "profile": "p.json", "bans": "/srv/relay/bans", ` +
			`"drafts": "/srv/relay/drafts", "control": "/run/relay/photos.sock"}]}`
	}
	writeSeeded(t, "FuzzReadConfig", path, configWith(""))
	c, err := readConfig(path)
	if err != nil {
		t.Fatalf("readConfig: %v", err)
	}
	if want := (httpserver.Limits{ReadHeader: config.Duration(10 * time.Second),
		Read: config.Duration(10 * time.Minute), Write: config.Duration(10 * time.Minute),
		Idle: config.Duration(2 * time.Minute), HeaderBytes: 16 << 10}); c.Limits != want {
		t.Errorf("no limits read as %+v, want the defaults %+v", c.Limits, want)
	}
	writeSeeded(t, "FuzzReadConfig", path, configWith(` "limits": {"read": "30m", "headerBytes": 8192},`))
	if c, err = readConfig(path); err != nil {
		t.Fatalf("readConfig: %v", err)
	}
	if c.Limits.Read != config.Duration(30*time.Minute) || c.Limits.HeaderBytes != 8192 ||
		c.Limits.ReadHeader != config.Duration(10*time.Second) || c.Limits.Write != config.Duration(10*time.Minute) {
		t.Errorf("limits read as %+v, want the two given and the defaults for the rest", c.Limits)
	}
	for _, key := range []string{"readHeader", "read", "write", "idle"} {
		writeSeeded(t, "FuzzReadConfig", path, configWith(` "limits": {"`+key+`": "0s"},`))
		_, err := readConfig(path)
		want := strict.Errors{{Path: "$.limits." + key, Problem: httpserver.Unbounded}}
		if got, isErrors := errors.AsType[strict.Errors](err); !isErrors || !slices.Equal(got, want) {
			t.Errorf("%s of zero: readConfig = %v, want %v", key, err, want)
		}
	}
	writeSeeded(t, "FuzzReadConfig", path, configWith(` "limits": {"headerBytes": 0},`))
	_, err = readConfig(path)
	want := strict.Errors{{Path: "$.limits.headerBytes", Problem: httpserver.Unbounded}}
	if got, isErrors := errors.AsType[strict.Errors](err); !isErrors || !slices.Equal(got, want) {
		t.Errorf("a header of no bytes: readConfig = %v, want %v", err, want)
	}
}

// TestReadConfigRefusesEachUnnamedFileInItsOrder: a namespace that names none of the files it shares with the relay is
// refused for each, in the order of a namespace's keys, alike on every reading: read often enough that an order Go's
// maps give, which starts at a random place, shows.
func TestReadConfigRefusesEachUnnamedFileInItsOrder(t *testing.T) {
	path := filepath.Join(t.TempDir(), "blob-server.json")
	writeSeeded(t, "FuzzReadConfig", path, `{"v": 1, "listen": ":8080", "namespaces": [{"name": "photos", `+
		`"hosts": ["`+host+`"], "store": "/srv/blobs/photos"}]}`)
	want := strict.Errors{{Path: "$.namespaces[0].profile", Problem: noFile},
		{Path: "$.namespaces[0].bans", Problem: noFile}, {Path: "$.namespaces[0].drafts", Problem: noFile},
		{Path: "$.namespaces[0].control", Problem: noFile}}
	for range 32 {
		_, err := readConfig(path)
		if got, isErrors := errors.AsType[strict.Errors](err); !isErrors || !slices.Equal(got, want) {
			t.Fatalf("readConfig = %v, want %v", err, want)
		}
	}
}

// hasProblem reports whether refusals hold problem.
func hasProblem(refusals strict.Errors, problem strict.Problem) bool {
	for _, refusal := range refusals {
		if refusal.Problem == problem {
			return true
		}
	}
	return false
}
