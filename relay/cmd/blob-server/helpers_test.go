package main

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"image"
	"image/color"
	"image/jpeg"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/blob"
	"github.com/noidme-git/NamusKit/relay/blobauth"
	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/blobstore"
	"github.com/noidme-git/NamusKit/relay/blobstore/blobstoretest"
	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/contract/contracttest"
	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/ratelimit"
	"github.com/noidme-git/NamusKit/relay/relaylink"
	"github.com/noidme-git/NamusKit/relay/spool"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// The fixture's hosts, in the domains kept for examples (RFC 2606).
const (
	host      = "media.example.com"
	otherHost = "files.example.org"
)

// start is the time each fixture's clock starts at.
var start = time.Date(2026, 12, 1, 9, 0, 0, 0, time.UTC)

// The keys the tests sign with.
var (
	alice = nostrtest.NewSigner("alice")
	bob   = nostrtest.NewSigner("bob")
)

// watchedClock is a manual clock that tells the test each wait the code starts, so the test moves the clock only
// once the code waits on it.
type watchedClock struct {
	*testkit.ManualClock
	waits chan time.Duration
}

func newWatchedClock() watchedClock {
	return watchedClock{ManualClock: testkit.NewManualClock(start), waits: make(chan time.Duration, 64)}
}

// After starts the wait, then tells the test of it.
func (c watchedClock) After(d time.Duration) <-chan time.Time {
	fire := c.ManualClock.After(d)
	c.waits <- d
	return fire
}

// waitFor waits until the code has started a wait on the clock, and returns how long it is.
func (c watchedClock) waitFor(t *testing.T) time.Duration {
	t.Helper()
	select {
	case d := <-c.waits:
		return d
	case <-time.After(10 * time.Second):
		t.Fatal("the code never waited on the clock")
		return 0
	}
}

// lines keeps the lines a fixture's parts log, as a log file would.
type lines struct {
	lock sync.Mutex
	kept []string
}

func (l *lines) write(line string) {
	l.lock.Lock()
	defer l.lock.Unlock()
	l.kept = append(l.kept, line)
}

func (l *lines) all() []string {
	l.lock.Lock()
	defer l.lock.Unlock()
	return append([]string(nil), l.kept...)
}

// publicImages is a profile for photos anyone may see: JPEG and PNG, checked by a classifier before they're served,
// open to reports, and a quota for each home network.
func publicImages() profile {
	return profile{
		V:       1,
		Rules:   blob.Rules{Types: []blob.Type{blob.JPEG, blob.PNG}, MaxBytes: 1 << 20, MaxPixels: 1 << 22, MaxSide: 4096},
		Safety:  safetyProfile{DefaultClass: "review", RetryFirst: config.Duration(time.Minute)},
		Reports: true,
		Auth:    authProfile{MaxLife: config.Duration(10 * time.Minute), ClockAhead: config.Duration(time.Minute)},
		Quota: quotaProfile{Allowances: []allowanceProfile{
			{Scope: ratelimit.ScopeNetwork64, BytesPerDay: 64 << 20, BlobsPerDay: 100, AtOnce: 4},
		}},
		Uploaders: uploadersAnyone,
	}
}

// sealedTransit is a profile for sealed bytes in transit: taken unread, served at once, gone after two days.
func sealedTransit() profile {
	return profile{
		V:         1,
		Rules:     blob.Rules{Types: []blob.Type{blob.Sealed}, MaxBytes: 4096},
		Safety:    safetyProfile{ServePending: true},
		Retention: retentionProfile{Lifetime: config.Duration(48 * time.Hour)},
		Auth:      authProfile{MaxLife: config.Duration(10 * time.Minute)},
		Quota: quotaProfile{Allowances: []allowanceProfile{
			{Scope: ratelimit.ScopeNetwork64, BytesPerDay: 1 << 20, BlobsPerDay: 100, AtOnce: 4},
		}},
		Uploaders: uploadersAnyone,
	}
}

// space is one namespace of a fixture: its fakes, and the site the server runs for it.
type space struct {
	name       string
	hosts      []string
	root       string
	store      blobstore.Store
	index      *blobstore.Index
	classifier *contracttest.Classifier
	purger     *contracttest.CachePurger
	known      *contracttest.KnownKeys // the keys its relay knows, where its uploaders are relayKnown
	drafts     *spool.Spool
	site       *site
}

// fixture is a server on fakes: an in-memory store for each namespace, a scripted classifier and purger, a real
// index and spool in temporary folders, a ban list the test sets, and a manual clock.
type fixture struct {
	t          *testing.T
	clock      watchedClock
	banData    []byte // the ban list's lines, as its file holds them
	banned     atomic.Pointer[bans.List]
	lines      *lines
	spaces     []*space
	namespaces blob.Namespaces[*site]
	handler    http.Handler
}

// spec is a namespace a fixture serves: its name, hosts and profile, and the relay whose events name its blobs and
// make its keys known, or none, with where its stored events are read, if not from relay; and the store that keeps
// its bytes, or none, for one in memory.
type spec struct {
	name    string
	hosts   []string
	profile profile
	relay   follow.Source
	stored  follow.Source
	store   blobstore.Store
}

// newFixture serves one namespace, "photos" on host, by p, with a classifier where p serves no pending blob, and the
// keys its relay knows, which know none until the test tells them, where p's uploaders are relayKnown.
func newFixture(t *testing.T, p profile) *fixture {
	t.Helper()
	return newFixtureOf(t, spec{name: "photos", hosts: []string{host}, profile: p})
}

// newFixtureOf serves the namespaces specs give, each with its own store, index, spool and fakes, and the checks of
// uploads against their rules that the server's namespaces share. A namespace with a relay knows the keys its relay
// knows from it, as the server does; one without, whose uploaders are relayKnown, knows those a fake is told of.
func newFixtureOf(t *testing.T, specs ...spec) *fixture {
	t.Helper()
	f := &fixture{t: t, clock: newWatchedClock(), lines: &lines{}}
	f.banned.Store(bans.Parse(nil))
	ruleChecks := newRuleChecks()
	var list []blob.Namespace[*site]
	for _, s := range specs {
		root := t.TempDir()
		store := s.store
		if store == nil {
			store = &blobstoretest.Store{}
		}
		sp := &space{name: s.name, hosts: s.hosts, root: root, store: store, purger: &contracttest.CachePurger{}}
		index, err := blobstore.OpenIndex(sp.store, journal.Options{Dir: root, Name: "index",
			Random: testkit.Random(s.name), Log: f.lines.write})
		if err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { _ = index.Close() })
		drafts, err := spool.Open(filepath.Join(root, "drafts"))
		if err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { _ = drafts.Close() })
		sp.index, sp.drafts = index, drafts
		var classifier contract.Classifier
		if !s.profile.Safety.ServePending {
			sp.classifier = &contracttest.Classifier{}
			classifier = sp.classifier
		}
		var known contract.KnownKeys
		if s.profile.Uploaders == uploadersRelayKnown && s.relay == nil {
			sp.known = &contracttest.KnownKeys{}
			known = sp.known
		}
		sp.site, err = newSite(s.profile, siteParts{name: s.name, hosts: s.hosts, store: sp.store, index: index,
			drafts: drafts, classifier: classifier, purger: sp.purger, known: known,
			relay: relaylink.Link{Live: s.relay, Stored: s.stored}, ruleChecks: ruleChecks, bans: f.banned.Load,
			clock: f.clock, random: testkit.Random("keyer " + s.name), log: f.lines.write})
		if err != nil {
			t.Fatalf("newSite(%s): %v", s.name, err)
		}
		f.spaces = append(f.spaces, sp)
		list = append(list, blob.Namespace[*site]{Name: s.name, Hosts: s.hosts, Store: root, Profile: sp.site})
	}
	namespaces, err := blob.NewNamespaces(list)
	if err != nil {
		t.Fatal(err)
	}
	f.namespaces = namespaces
	f.serve(proxy{})
	return f
}

// serve answers the fixture's requests with a handler that reads clients' addresses as p says.
func (f *fixture) serve(p proxy) {
	f.handler = newHandler(f.namespaces, p)
}

// start runs each namespace's safety checks, and its follower of the keys its relay knows where it has one, until
// the test ends, and waits for them when it does.
func (f *fixture) start() {
	ctx, cancel := context.WithCancel(context.Background())
	var following sync.WaitGroup
	for _, sp := range f.spaces {
		sp.site.safety.start(ctx)
		if sp.site.authors != nil {
			following.Go(func() { _ = sp.site.authors.run(ctx) })
		}
	}
	f.t.Cleanup(func() {
		cancel()
		following.Wait()
		for _, sp := range f.spaces {
			sp.site.safety.wait()
		}
	})
}

// only is the fixture's one namespace.
func (f *fixture) only() *space {
	return f.spaces[0]
}

// ban adds entries to the ban list the namespaces read.
func (f *fixture) ban(entries ...bans.Entry) {
	f.t.Helper()
	data, err := f.banned.Load().Append(entries...)
	if err != nil {
		f.t.Fatal(err)
	}
	f.banData = append(f.banData, data...)
	f.banned.Store(bans.Parse(f.banData))
}

// do sends a request to the server and returns its answer.
func (f *fixture) do(r *http.Request) *http.Response {
	f.t.Helper()
	recorder := httptest.NewRecorder()
	f.handler.ServeHTTP(recorder, r)
	answer := recorder.Result()
	if got := answer.Header.Get("Access-Control-Allow-Origin"); got != "*" {
		f.t.Errorf("%s %s answered Access-Control-Allow-Origin %q, want *", r.Method, r.URL, got)
	}
	return answer
}

// hold keeps data in sp as a blob uploaded by owner, with its record edited by edit, as a server that took it before.
func (sp *space) hold(t *testing.T, data []byte, mediaType string, owner string, edit func(*bloblife.Record)) string {
	t.Helper()
	hash := hashOf(data)
	upload, err := sp.store.Create()
	if err != nil {
		t.Fatal(err)
	}
	defer upload.Discard()
	if _, err := upload.Write(data); err != nil {
		t.Fatal(err)
	}
	record := bloblife.Record{Blob: contract.BlobRef{Hash: hash, Type: mediaType, Size: int64(len(data))},
		Owners: []string{owner}, Stored: start, LastUploaded: start, Safety: contract.SafetyClean}
	if edit != nil {
		edit(&record)
	}
	_, _, err = sp.index.Update(hash, func(bloblife.Record) (bloblife.Record, bloblife.Effects, error) {
		return record, bloblife.Effects{}, upload.Commit(hash)
	})
	if err != nil {
		t.Fatal(err)
	}
	return hash
}

// holds reports whether sp's store holds bytes under hash.
func (sp *space) holds(hash string) bool {
	file, err := sp.store.Open(hash)
	if err != nil {
		return false
	}
	_ = file.Close()
	return true
}

// photo is a small JPEG, different for each seed, as an encoder writes one: no metadata.
func photo(t *testing.T, seed byte) []byte {
	t.Helper()
	picture := image.NewRGBA(image.Rect(0, 0, 16, 12))
	for x := range 16 {
		for y := range 12 {
			picture.Set(x, y, color.RGBA{R: seed, G: byte(x * 16), B: byte(y * 20), A: 255})
		}
	}
	var out bytes.Buffer
	if err := jpeg.Encode(&out, picture, &jpeg.Options{Quality: 80}); err != nil {
		t.Fatal(err)
	}
	return out.Bytes()
}

// hashOf is data's SHA-256, as 64 lowercase hex digits.
func hashOf(data []byte) string {
	sum := sha256.Sum256(data)
	return hex.EncodeToString(sum[:])
}

// authorization is the Authorization header of a request signer authorizes for verb, as the kit's client signs
// one: made a few seconds before at, good for ten minutes, naming each of hashes in an x tag, edited by edit.
func authorization(t *testing.T, signer nostrtest.Signer, verb blobauth.Verb, at time.Time, edit func(*nostr.Event),
	hashes ...string) string {
	t.Helper()
	created := at.Add(-5 * time.Second).Unix()
	tags := [][]string{{"t", string(verb)}, {"expiration", strconv.FormatInt(created+600, 10)}}
	for _, hash := range hashes {
		tags = append(tags, []string{"x", hash})
	}
	event := nostr.Event{CreatedAt: created, Kind: blobauth.Kind, Content: "Authorize", Tags: tags}
	if edit != nil {
		edit(&event)
	}
	signed, err := signer.Sign(context.Background(), event)
	if err != nil {
		t.Fatal(err)
	}
	raw, err := json.Marshal(signed)
	if err != nil {
		t.Fatal(err)
	}
	return "Nostr " + base64.StdEncoding.EncodeToString(raw)
}

// request makes a request to the server at target, a path on host, with body and the headers given in pairs.
func request(method, target string, body []byte, headers ...string) *http.Request {
	var reader io.Reader
	if body != nil {
		reader = bytes.NewReader(body)
	}
	r := httptest.NewRequest(method, "https://"+host+target, reader)
	for i := 0; i+1 < len(headers); i += 2 {
		r.Header.Set(headers[i], headers[i+1])
	}
	return r
}

// upload is a PUT /upload of data by signer, with X-SHA-256 and an authorization for its hash.
func (f *fixture) upload(signer nostrtest.Signer, data []byte) *http.Response {
	f.t.Helper()
	hash := hashOf(data)
	return f.do(request(http.MethodPut, "/upload", data, "X-SHA-256", hash,
		"Authorization", authorization(f.t, signer, blobauth.VerbUpload, f.clock.Now(), nil, hash)))
}

// readBody reads an answer's body whole.
func readBody(t *testing.T, answer *http.Response) []byte {
	t.Helper()
	body, err := io.ReadAll(answer.Body)
	if err != nil {
		t.Fatal(err)
	}
	return body
}

// reasonOf reads an answer's X-Reason, failing the test when it isn't a reason as package nostr writes one.
func reasonOf(t *testing.T, answer *http.Response) nostr.Reason {
	t.Helper()
	reason, err := nostr.ParseReason(answer.Header.Get("X-Reason"))
	if err != nil {
		t.Fatalf("X-Reason %q isn't a reason: %v", answer.Header.Get("X-Reason"), err)
	}
	return reason
}

// wantRefusal checks that answer refuses with status, X-Reason's code and rule, and no cache may keep it.
func wantRefusal(t *testing.T, answer *http.Response, status int, code nostr.Code, rule string) {
	t.Helper()
	if answer.StatusCode != status {
		t.Fatalf("status %d, want %d (X-Reason %q)", answer.StatusCode, status, answer.Header.Get("X-Reason"))
	}
	if reason := reasonOf(t, answer); reason.Code != code || reason.Rule != rule {
		t.Errorf("X-Reason %q, want code %s and rule %q", answer.Header.Get("X-Reason"), code, rule)
	}
	if got := answer.Header.Get("Cache-Control"); got != "no-store" {
		t.Errorf("a refusal's Cache-Control is %q, want no-store", got)
	}
}

// descriptorOf reads an answer's body as a blob's descriptor.
func descriptorOf(t *testing.T, answer *http.Response) bloblife.Descriptor {
	t.Helper()
	var d bloblife.Descriptor
	if err := json.Unmarshal(readBody(t, answer), &d); err != nil {
		t.Fatalf("the answer isn't a descriptor: %v", err)
	}
	return d
}

// writeFile writes a file the test reads back as a configuration, making its folders.
func writeFile(t *testing.T, path, text string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(strings.TrimSpace(text)+"\n"), 0o600); err != nil {
		t.Fatal(err)
	}
}
