package main

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/contract/contracttest"
	"github.com/noidme-git/NamusKit/relay/httpauth"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/rights"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/wrap"
)

// origin is where the tests' export route is reached from outside.
const origin = "https://relay.example.org"

// fakeExports stands in for package rights' exports: it answers each request as a test scripts it, and records what
// it was asked.
type fakeExports struct {
	link     rights.Link
	err      error  // what Export and Download fail with; nil for none
	document []byte // what Download gives
	asked    []httpauth.Request
	headers  []string
	paths    []string
}

// Export records the request and gives the scripted link.
func (f *fakeExports) Export(_ context.Context, header string, request httpauth.Request) (rights.Link, error) {
	f.headers = append(f.headers, header)
	f.asked = append(f.asked, request)
	return f.link, f.err
}

// Download records the path and gives the scripted document.
func (f *fakeExports) Download(_ context.Context, path string) ([]byte, error) {
	f.paths = append(f.paths, path)
	return f.document, f.err
}

// noTally counts nothing.
type noTally struct{}

// Add counts nothing.
func (noTally) Add(string, int) {}

// exportRoute is the export route over exports, as the worker serves it, on clock, taking burst requests from a
// network at once.
func exportRoute(t *testing.T, exports exporter, clock *testkit.ManualClock, burst int) http.Handler {
	t.Helper()
	handler, err := newExportHandler(exports, exportConfig{Listen: "[::1]:7790", Origin: origin,
		ClientHeader: "X-Client-Address", Burst: burst, Every: config.Duration(config30s)}, clock.Now,
		testkit.Random("export"), noTally{})
	if err != nil {
		t.Fatalf("newExportHandler: %v", err)
	}
	return handler
}

// config30s is a pace of a request each 30 seconds.
const config30s = 30 * time.Second

// ask asks route with a request of method for target, from the client address from, with an authorization and a
// body, and returns the answer.
func ask(route http.Handler, method, target, from, authorization, body string) *http.Response {
	request := httptest.NewRequest(method, target, strings.NewReader(body))
	request.Header.Set("X-Client-Address", from)
	if authorization != "" {
		request.Header.Set("Authorization", authorization)
	}
	recorder := httptest.NewRecorder()
	route.ServeHTTP(recorder, request)
	return recorder.Result()
}

// TestAnExportIsAskedForAtItsRoute: a GET of the export route, its credential in its Authorization header, is checked
// against the URL people reach the route at, from the configuration, never the Host header the request gives, and is
// answered with the export's link under that origin and when it expires, which no cache keeps.
func TestAnExportIsAskedForAtItsRoute(t *testing.T) {
	clock := testkit.NewManualClock(start)
	number, err := cases.ParseTicketNumber("R-0000-0000-0001")
	if err != nil {
		t.Fatal(err)
	}
	exports := &fakeExports{link: rights.Link{Ticket: number, Ref: "0123456789abcdef0123456789abcdef",
		Expires: start.Add(7 * 24 * time.Hour)}}
	route := exportRoute(t, exports, clock, 3)

	answer := ask(route, http.MethodGet, "http://[::1]:7790"+rights.ExportPath+"?x=1", "2001:db8::1",
		"Nostr credential", "")
	if answer.StatusCode != http.StatusOK {
		t.Fatalf("the export route answered %d, want 200", answer.StatusCode)
	}
	if len(exports.asked) != 1 || exports.asked[0].URL != origin+rights.ExportPath+"?x=1" ||
		exports.asked[0].Method != http.MethodGet || exports.headers[0] != "Nostr credential" {
		t.Errorf("the export was asked for with %+v, want a GET of the route at the configured origin", exports.asked)
	}
	var got struct {
		V       int    `json:"v"`
		Link    string `json:"link"`
		Expires int64  `json:"expires"`
	}
	if err := json.NewDecoder(answer.Body).Decode(&got); err != nil {
		t.Fatalf("the answer isn't JSON: %v", err)
	}
	if got.V != 1 || got.Link != origin+exports.link.Path() || got.Expires != exports.link.Expires.Unix() {
		t.Errorf("the answer is %+v, want the link under the origin and its expiry", got)
	}
	if answer.Header.Get("Cache-Control") != "no-store" {
		t.Errorf("Cache-Control is %q, want no-store", answer.Header.Get("Cache-Control"))
	}
}

// TestAnExportsLinkGivesTheExport: a GET of a link below the route gives the export rights' Download gives for its
// path, as JSON.
func TestAnExportsLinkGivesTheExport(t *testing.T) {
	clock := testkit.NewManualClock(start)
	exports := &fakeExports{document: []byte(`{"v":1,"parts":[]}`)}
	route := exportRoute(t, exports, clock, 3)
	path := rights.ExportPath + "/R-0000-0000-0001/0123456789abcdef0123456789abcdef"

	answer := ask(route, http.MethodGet, "http://[::1]:7790"+path, "192.0.2.7", "", "")
	body, _ := io.ReadAll(answer.Body)
	if answer.StatusCode != http.StatusOK || string(body) != string(exports.document) ||
		answer.Header.Get("Content-Type") != "application/json" {
		t.Errorf("the link answered %d, %q, %q; want 200 and the export as JSON", answer.StatusCode, body,
			answer.Header.Get("Content-Type"))
	}
	if len(exports.paths) != 1 || exports.paths[0] != path {
		t.Errorf("Download was asked for %q, want the link's path", exports.paths)
	}
}

// TestTheExportRouteAnswersEachRefusal: each of rights' refusals, and a request the route itself refuses, is answered
// with its own status, and none says more than its status: a credential that doesn't pass, a link to no export, one
// that expired, one damaged, a store that failed; a method but GET; a body over the route's limit; a path that isn't
// the route's; and a client address the proxy didn't give.
func TestTheExportRouteAnswersEachRefusal(t *testing.T) {
	link := rights.ExportPath + "/R-0000-0000-0001/0123456789abcdef0123456789abcdef"
	tests := []struct {
		name   string
		err    error
		method string
		target string
		from   string
		body   string
		want   int
	}{
		{"a credential that doesn't pass", rights.ErrCredential, http.MethodGet, rights.ExportPath, "192.0.2.7", "",
			http.StatusUnauthorized},
		{"a link to no export", rights.ErrNoExport, http.MethodGet, link, "192.0.2.7", "", http.StatusNotFound},
		{"a link that expired", rights.ErrExpired, http.MethodGet, link, "192.0.2.7", "", http.StatusGone},
		{"an export kept damaged", rights.ErrDamaged, http.MethodGet, link, "192.0.2.7", "", http.StatusNotFound},
		{"a store that failed", errors.New("disk full"), http.MethodGet, rights.ExportPath, "192.0.2.7", "",
			http.StatusServiceUnavailable},
		{"a POST", nil, http.MethodPost, rights.ExportPath, "192.0.2.7", "", http.StatusMethodNotAllowed},
		{"a body over the limit", nil, http.MethodGet, rights.ExportPath, "192.0.2.7",
			strings.Repeat("x", exportBodyLimit+1), http.StatusRequestEntityTooLarge},
		{"a path that isn't the route's", nil, http.MethodGet, "/rights/v1/exports", "192.0.2.7", "",
			http.StatusNotFound},
		{"no client address", nil, http.MethodGet, rights.ExportPath, "", "", http.StatusBadRequest},
		{"a client address that isn't one", nil, http.MethodGet, rights.ExportPath, "192.0.2.7, 192.0.2.8", "",
			http.StatusBadRequest},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			exports := &fakeExports{err: tc.err}
			route := exportRoute(t, exports, testkit.NewManualClock(start), 3)
			answer := ask(route, tc.method, "http://[::1]:7790"+tc.target, tc.from, "Nostr credential", tc.body)
			if answer.StatusCode != tc.want {
				t.Fatalf("the route answered %d, want %d", answer.StatusCode, tc.want)
			}
			body, _ := io.ReadAll(answer.Body)
			if strings.Contains(string(body), "disk full") {
				t.Errorf("the answer %q tells the store's error", body)
			}
			if tc.want == http.StatusMethodNotAllowed && answer.Header.Get("Allow") != http.MethodGet {
				t.Errorf("Allow is %q, want GET", answer.Header.Get("Allow"))
			}
		})
	}
}

// TestTheExportRouteLimitsEachNetwork: each request rights takes writes for good, a case or a read the sealed store
// keeps, so the route takes a burst of requests from a network, and then one each pace, answering the rest with how
// long to wait; another network has a burst of its own.
func TestTheExportRouteLimitsEachNetwork(t *testing.T) {
	clock := testkit.NewManualClock(start)
	exports := &fakeExports{err: rights.ErrCredential}
	route := exportRoute(t, exports, clock, 2)
	for range 2 {
		if answer := ask(route, http.MethodGet, rights.ExportPath, "2001:db8:1:1::1", "", ""); answer.StatusCode !=
			http.StatusUnauthorized {
			t.Fatalf("a request within the burst answered %d, want rights' 401", answer.StatusCode)
		}
	}
	// Another address of the same home network shares its bucket.
	answer := ask(route, http.MethodGet, rights.ExportPath, "2001:db8:1:1::2", "", "")
	if answer.StatusCode != http.StatusTooManyRequests {
		t.Fatalf("a request past the burst answered %d, want 429", answer.StatusCode)
	}
	if wait, err := strconv.Atoi(answer.Header.Get("Retry-After")); err != nil || wait < 1 || wait > 30 {
		t.Errorf("Retry-After is %q, want the seconds to the next token, at most the pace's 30",
			answer.Header.Get("Retry-After"))
	}
	if answer := ask(route, http.MethodGet, rights.ExportPath, "2001:db8:2:1::1", "", ""); answer.StatusCode !=
		http.StatusUnauthorized {
		t.Errorf("another network's request answered %d, want rights' 401", answer.StatusCode)
	}
	clock.Advance(config30s)
	if answer := ask(route, http.MethodGet, rights.ExportPath, "2001:db8:1:1::1", "", ""); answer.StatusCode !=
		http.StatusUnauthorized {
		t.Errorf("a request a pace later answered %d, want rights' 401", answer.StatusCode)
	}
	if len(exports.asked) != 4 {
		t.Errorf("rights was asked %d times, want only the 4 requests the limit let through", len(exports.asked))
	}
}

// TestTheExportRouteListensOnLoopbackAlone: the route listens on a loopback address and port alone, which only the
// operator's proxy reaches from outside, and makes its links under an https origin with no path; the server times out
// a slow client's headers, body, answer and idle connection, and bounds its headers.
func TestTheExportRouteListensOnLoopbackAlone(t *testing.T) {
	good := exportConfig{Listen: "[::1]:7790", Origin: origin}
	tests := []struct {
		name    string
		change  func(*exportConfig)
		path    string
		problem strict.Problem
	}{
		{"an address outside the host", func(c *exportConfig) { c.Listen = "192.0.2.1:7790" }, "$.export.listen",
			notLoopback},
		{"every address", func(c *exportConfig) { c.Listen = "[::]:7790" }, "$.export.listen",
			notLoopback},
		{"a name for the address", func(c *exportConfig) { c.Listen = "localhost:7790" }, "$.export.listen",
			notLoopback},
		{"no port", func(c *exportConfig) { c.Listen = "::1" }, "$.export.listen", notLoopback},
		{"an origin over http", func(c *exportConfig) { c.Origin = "http://relay.example.org" }, "$.export.origin",
			config.BadOrigin},
		{"an origin with a path", func(c *exportConfig) { c.Origin = origin + "/x" }, "$.export.origin", config.BadOrigin},
		{"an origin with a port and no host", func(c *exportConfig) { c.Origin = "https://:443" }, "$.export.origin",
			config.BadOrigin},
		{"an origin with an empty query", func(c *exportConfig) { c.Origin = origin + "?" }, "$.export.origin",
			config.BadOrigin},
		{"an origin with an empty fragment", func(c *exportConfig) { c.Origin = origin + "#" }, "$.export.origin",
			config.BadOrigin},
		{"a burst below zero", func(c *exportConfig) { c.Burst = -1 }, "$.export.burst", badPace},
	}
	var none strict.Collector
	if good.check("$.export", &none); none.Err() != nil {
		t.Fatalf("check refused %+v: %v", good, none.Err())
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			c := good
			tc.change(&c)
			testkit.CheckSeeds(t, "FuzzReadConfig", configServing(fmt.Sprintf(
				`"export":{"listen":%q,"origin":%q,"burst":%d}`, c.Listen, c.Origin, c.Burst)))
			var collected strict.Collector
			c.check("$.export", &collected)
			var refusals strict.Errors
			if err := collected.Err(); !errors.As(err, &refusals) || len(refusals) != 1 ||
				refusals[0].Path != tc.path || refusals[0].Problem != tc.problem {
				t.Fatalf("check = %v, want %q at %s", err, tc.problem, tc.path)
			}
		})
	}
}

// TestTheExportRouteIsServedWithinItsBounds: the export route's server keeps every bound (package httpserver), its
// header within 16 KiB and its answer's wait past the route's own work; it reads no request's body past
// exportBodyLimit, whatever the route reads; and its own error log, whose lines may name a client, is counted as
// exports.broken, never written.
func TestTheExportRouteIsServedWithinItsBounds(t *testing.T) {
	limits := exportLimits()
	var bounded strict.Collector
	if limits.Check("$.limits", &bounded); bounded.Err() != nil || limits.HeaderBytes > 16<<10 ||
		time.Duration(limits.Write) <= exportWork {
		t.Errorf("the export route's limits are %+v (%v); want each bound, a header within 16 KiB and an answer's "+
			"wait past the route's work", limits, bounded.Err())
	}
	listener, err := net.Listen("tcp", "[::1]:0")
	if err != nil {
		t.Fatal(err)
	}
	counted := newCounted(t, testkit.NewManualClock(start), func(string) {})
	read := make(chan error, 1)
	handler := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/fault" {
			panic("a fault in the route")
		}
		_, err := io.Copy(io.Discard, r.Body)
		read <- err
	})
	ctx, cancel := context.WithCancel(context.Background())
	served := make(chan error, 1)
	go func() { served <- serveExports(ctx, listener, handler, counted) }()
	base := "http://" + listener.Addr().String()
	answer, err := http.Post(base+rights.ExportPath, "application/json",
		strings.NewReader(strings.Repeat("a", exportBodyLimit+1)))
	if err != nil {
		t.Fatal(err)
	}
	_ = answer.Body.Close()
	if tooLarge, isTooLarge := errors.AsType[*http.MaxBytesError](<-read); !isTooLarge ||
		tooLarge.Limit != exportBodyLimit {
		t.Errorf("a body past the route's bound read as %v, want it cut off at %d bytes", tooLarge, exportBodyLimit)
	}
	if answer, err := http.Get(base + "/fault"); err == nil {
		_ = answer.Body.Close()
		t.Errorf("a route's fault answered %d, want the connection closed", answer.StatusCode)
	}
	counted.waitFor(t, "exports.broken", 1)
	cancel()
	if err := <-served; err != nil {
		t.Errorf("serveExports = %v, want nil once its context ended", err)
	}
}

// credentialFor is an Authorization header with the credential (NIP-98) seed's key signed at for a GET of url.
func credentialFor(t *testing.T, seed, url string, at time.Time) string {
	t.Helper()
	event, err := nostrtest.NewSigner(seed).Sign(context.Background(), nostr.Event{CreatedAt: at.Unix(),
		Kind: httpauth.Kind, Tags: [][]string{{"u", url}, {"method", http.MethodGet}}})
	if err != nil {
		t.Fatal(err)
	}
	raw, err := json.Marshal(event)
	if err != nil {
		t.Fatal(err)
	}
	return "Nostr " + base64.StdEncoding.EncodeToString(raw)
}

// TestTheWorkersRightsMakeAnExport: the export route over the rights the worker opens, on its own case journal and
// sealed store, makes a key's export for a request its credential signs, and its link then serves the export, sealed
// from the operator's key to the key it's about, which that key's holder opens: a document of the key's cases and the
// operator's labels about it, which the relay stores.
func TestTheWorkersRightsMakeAnExport(t *testing.T) {
	r := openTestWorker(t)
	person := nostrtest.NewSigner("person")
	operator := nostrtest.NewSigner(operatorSeed)
	label, err := operator.Sign(context.Background(), nostr.Event{CreatedAt: start.Add(-time.Hour).Unix(),
		Kind: 1985, Tags: [][]string{{"L", "moderation"}, {"l", "warning", "moderation"}, {"p", person.PublicKey()}}})
	if err != nil {
		t.Fatal(err)
	}
	r.source.Store(label)
	handler, err := newExportHandler(r.opened.rights, exportConfig{Listen: "[::1]:7790", Origin: origin}, r.clock.Now,
		testkit.Random("export"), noTally{})
	if err != nil {
		t.Fatal(err)
	}
	asked := ask(handler, http.MethodGet, "http://[::1]:7790"+rights.ExportPath, "", credentialFor(t, "person",
		origin+rights.ExportPath, start), "")
	if asked.StatusCode != http.StatusOK {
		t.Fatalf("the export route answered %d, want 200", asked.StatusCode)
	}
	var link struct {
		Link string `json:"link"`
	}
	if err := json.NewDecoder(asked.Body).Decode(&link); err != nil || !strings.HasPrefix(link.Link, origin) {
		t.Fatalf("the answer's link is %q (%v), want one under the origin", link.Link, err)
	}
	served := ask(handler, http.MethodGet, "http://[::1]:7790"+strings.TrimPrefix(link.Link, origin), "", "", "")
	if served.StatusCode != http.StatusOK {
		t.Fatalf("the link answered %d, want 200", served.StatusCode)
	}
	var kept struct {
		From  string   `json:"from"`
		Parts []string `json:"parts"`
	}
	if err := json.NewDecoder(served.Body).Decode(&kept); err != nil || kept.From != operator.PublicKey() ||
		len(kept.Parts) == 0 {
		t.Fatalf("the export served is from %q in %d parts (%v); want the operator's, sealed", kept.From,
			len(kept.Parts), err)
	}
	holder := contracttest.NewMailbox("person", nil, r.clock.Now, wrap.Options{})
	var document strings.Builder
	for _, part := range kept.Parts {
		text, err := holder.OpenSealed(context.Background(), part, kept.From)
		if err != nil {
			t.Fatalf("the person can't open the export: %v", err)
		}
		document.Write(text)
	}
	var export struct {
		Key    string        `json:"key"`
		Labels []nostr.Event `json:"labels"`
	}
	if err := json.Unmarshal([]byte(document.String()), &export); err != nil {
		t.Fatalf("the export isn't JSON: %v", err)
	}
	if export.Key != person.PublicKey() || len(export.Labels) != 1 || export.Labels[0].ID != label.ID {
		t.Errorf("the export is of %q with %d labels; want the person's, with the operator's label about them",
			export.Key, len(export.Labels))
	}
}
