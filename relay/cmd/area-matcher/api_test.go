package main

import (
	"context"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"syscall"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/httpauth"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/reload"
	"github.com/noidme-git/NamusKit/relay/replay"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/vectors"
	"github.com/noidme-git/NamusKit/relay/watch"
	"github.com/noidme-git/NamusKit/relay/watchstore"
)

// The origin the tests' API is reached at, and the time its clock starts at.
const (
	testOrigin = "https://relay.example.org"
	testStart  = 1_800_000_000
)

// watchBody is a watch's body as a device sends it, ending a day after the tests' start.
const watchBody = `{"cells":["tdr1v","tdr1y"],"expires":1800086400,"kinds":[30402],"labelNamespace":"ugc",` +
	`"labels":["free"],"pass":"+/8AAQ==","quietPeriodSeconds":900,"topics":["bikes","books"]}`

// The people of the tests: owners of watches.
func alice() nostrtest.Signer { return nostrtest.NewSigner("alice") }
func bob() nostrtest.Signer   { return nostrtest.NewSigner("bob") }
func carol() nostrtest.Signer { return nostrtest.NewSigner("carol") }

// apiFixture is an API over a store in a new folder, on a clock the test moves, with the outcomes it counted and the
// watch events it told of.
type apiFixture struct {
	api     *watchAPI
	store   *watchstore.Store
	clock   *testkit.ManualClock
	counted []string
	told    toldEvents
}

// toldEvents records the watch events an API tells of, each as what it tells and the watch's ID.
type toldEvents []string

func (e *toldEvents) drop(keys ...watch.Key) {
	for _, key := range keys {
		*e = append(*e, "drop "+key.ID)
	}
}

// newAPIFixture makes an API over a store that keeps limits, reading its profile from profiles: the default limits when
// nil.
func newAPIFixture(t *testing.T, limits watchstore.Limits, profiles func() profile) *apiFixture {
	t.Helper()
	clock := testkit.NewManualClock(time.Unix(testStart, 0))
	store, err := watchstore.Open(watchstore.Options{Dir: t.TempDir(), Name: "watches", Limits: limits,
		Now: clock.Now})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = store.Close() })
	if profiles == nil {
		profiles = func() profile { return profile{limits: watch.DefaultLimits()} }
	}
	f := &apiFixture{store: store, clock: clock}
	f.api = &watchAPI{store: store, profile: profiles, origin: testOrigin, bodyBytes: 4096, credentialAge: time.Minute,
		spent: replay.New[string](100), events: &f.told, now: clock.Now,
		count: func(name string) { f.counted = append(f.counted, name) },
		log:   func(line string) { t.Errorf("the API logged %q", line) }}
	return f
}

// credential is the Authorization header's value for a request by signer, to method and url with body, dated at.
func credential(t *testing.T, signer nostrtest.Signer, method, url, body string, at time.Time) string {
	t.Helper()
	tags := [][]string{{"u", url}, {"method", method}}
	if body != "" {
		sum := sha256.Sum256([]byte(body))
		tags = append(tags, []string{"payload", hex.EncodeToString(sum[:])})
	}
	event, err := signer.Sign(context.Background(), nostr.Event{CreatedAt: at.Unix(), Kind: httpauth.Kind, Tags: tags})
	if err != nil {
		t.Fatal(err)
	}
	data, err := event.MarshalJSON()
	if err != nil {
		t.Fatal(err)
	}
	return "Nostr " + base64.StdEncoding.EncodeToString(data)
}

// signed is a request to target, the path and query as sent, with body and a credential signer makes for it now, once
// the seeds of FuzzWatchID hold target.
func (f *apiFixture) signed(t *testing.T, signer nostrtest.Signer, method, target, body string) *http.Request {
	t.Helper()
	testkit.CheckSeeds(t, "FuzzWatchID", []byte(target))
	r := httptest.NewRequest(method, target, strings.NewReader(body))
	r.Header.Set("Authorization", credential(t, signer, method, testOrigin+target, body, f.clock.Now()))
	return r
}

// send sends a request for the watch saved-1, by method with body, whose credential is header: one copied on its way
// when header was sent before.
func (f *apiFixture) send(method, header, body string) *httptest.ResponseRecorder {
	r := httptest.NewRequest(method, "/watch/v1/saved-1", strings.NewReader(body))
	r.Header.Set("Authorization", header)
	return f.do(r)
}

// do sends r to the API, and gives its answer.
func (f *apiFixture) do(r *http.Request) *httptest.ResponseRecorder {
	answer := httptest.NewRecorder()
	f.api.ServeHTTP(answer, r)
	return answer
}

// wantStatus fails the test when answer's status isn't want.
func wantStatus(t *testing.T, what string, answer *httptest.ResponseRecorder, want int) {
	t.Helper()
	if answer.Code != want {
		t.Fatalf("%s: answered %d %q, want %d", what, answer.Code, answer.Body.String(), want)
	}
}

// TestAWatchIsPutAndDeleted: a watch put with its owner's credential is kept under the owner's key and its ID, the
// ID percent-decoded from its one path segment; deleted, it's gone, and a delete again finds none. The alerter is told
// of the watch let go only once the store has.
func TestAWatchIsPutAndDeleted(t *testing.T) {
	f := newAPIFixture(t, watchstore.DefaultLimits(), nil)
	answer := f.do(f.signed(t, alice(), http.MethodPut, "/watch/v1/saved%2F6%20b", watchBody))
	wantStatus(t, "the put", answer, http.StatusNoContent)
	key := watch.Key{Owner: alice().PublicKey(), ID: "saved/6 b"}
	kept, _, found := f.store.Get(key)
	if !found || !slices.Equal(kept.Cells, []string{"tdr1v", "tdr1y"}) || kept.QuietPeriod != 15*time.Minute ||
		!kept.Expires.Equal(time.Unix(1_800_086_400, 0)) {
		t.Fatalf("the store keeps %+v (%t) under the owner's key, want the watch put", kept, found)
	}

	f.clock.Advance(time.Second)
	wantStatus(t, "the delete", f.do(f.signed(t, alice(), http.MethodDelete, "/watch/v1/saved%2F6%20b", "")),
		http.StatusNoContent)
	if _, _, found := f.store.Get(key); found {
		t.Fatal("the store keeps the watch deleted")
	}
	f.clock.Advance(time.Second)
	wantStatus(t, "a delete again", f.do(f.signed(t, alice(), http.MethodDelete, "/watch/v1/saved%2F6%20b", "")),
		http.StatusNotFound)
	if want := []string{"watches.put", "watches.deleted", "watches.unknown"}; !slices.Equal(f.counted, want) {
		t.Errorf("counted %v, want %v", f.counted, want)
	}
	if want := (toldEvents{"drop saved/6 b"}); !slices.Equal(f.told, want) {
		t.Errorf("told of %v, want %v", f.told, want)
	}
}

// TestAnotherKeyReachesOnlyItsOwnWatches: another key's request for an ID is answered as for a watch the matcher
// doesn't have: its delete finds none, and its put keeps a watch of its own beside the owner's, which stays.
func TestAnotherKeyReachesOnlyItsOwnWatches(t *testing.T) {
	f := newAPIFixture(t, watchstore.DefaultLimits(), nil)
	wantStatus(t, "alice's put", f.do(f.signed(t, alice(), http.MethodPut, "/watch/v1/saved-1", watchBody)),
		http.StatusNoContent)
	wantStatus(t, "bob's delete", f.do(f.signed(t, bob(), http.MethodDelete, "/watch/v1/saved-1", "")),
		http.StatusNotFound)
	other := strings.Replace(watchBody, `"tdr1v","tdr1y"`, `"u4pru"`, 1)
	wantStatus(t, "bob's put", f.do(f.signed(t, bob(), http.MethodPut, "/watch/v1/saved-1", other)),
		http.StatusNoContent)
	alices, _, found := f.store.Get(watch.Key{Owner: alice().PublicKey(), ID: "saved-1"})
	if !found || !slices.Equal(alices.Cells, []string{"tdr1v", "tdr1y"}) {
		t.Errorf("alice's watch is %+v (%t), want hers as she put it", alices, found)
	}
	bobs, _, found := f.store.Get(watch.Key{Owner: bob().PublicKey(), ID: "saved-1"})
	if !found || !slices.Equal(bobs.Cells, []string{"u4pru"}) {
		t.Errorf("bob's watch is %+v (%t), want his own", bobs, found)
	}
}

// TestACredentialIsTakenOnce: a request copied on its way, its credential and all, is refused when it comes again
// within the credential's window: a put again can't bring back a watch its owner deleted, nor a delete again remove
// the watch its owner put back.
func TestACredentialIsTakenOnce(t *testing.T) {
	f := newAPIFixture(t, watchstore.DefaultLimits(), nil)
	put := credential(t, alice(), http.MethodPut, testOrigin+"/watch/v1/saved-1", watchBody, f.clock.Now())
	wantStatus(t, "the put", f.send(http.MethodPut, put, watchBody), http.StatusNoContent)
	f.clock.Advance(time.Second)
	remove := credential(t, alice(), http.MethodDelete, testOrigin+"/watch/v1/saved-1", "", f.clock.Now())
	wantStatus(t, "the delete", f.send(http.MethodDelete, remove, ""), http.StatusNoContent)

	f.clock.Advance(time.Second)
	wantStatus(t, "the put copied", f.send(http.MethodPut, put, watchBody), http.StatusUnauthorized)
	if _, _, found := f.store.Get(watch.Key{Owner: alice().PublicKey(), ID: "saved-1"}); found {
		t.Fatal("a put copied brought back the watch its owner deleted")
	}
	wantStatus(t, "the put again", f.do(f.signed(t, alice(), http.MethodPut, "/watch/v1/saved-1", watchBody)),
		http.StatusNoContent)
	wantStatus(t, "the delete copied", f.send(http.MethodDelete, remove, ""), http.StatusUnauthorized)
	if _, _, found := f.store.Get(watch.Key{Owner: alice().PublicKey(), ID: "saved-1"}); !found {
		t.Fatal("a delete copied removed the watch its owner put back")
	}
}

// TestACredentialCopiedIsRefusedToTheLast: a credential is taken once for as long as it passes, its last instant
// included, so a request copied and kept until then is refused too; an instant later its date is outside the window.
func TestACredentialCopiedIsRefusedToTheLast(t *testing.T) {
	for _, tc := range []struct {
		name  string
		after time.Duration
	}{
		{"an instant before its last", time.Minute - 1},
		{"its last instant", time.Minute},
		{"an instant after its last", time.Minute + 1},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f := newAPIFixture(t, watchstore.DefaultLimits(), nil)
			put := credential(t, alice(), http.MethodPut, testOrigin+"/watch/v1/saved-1", watchBody, f.clock.Now())
			wantStatus(t, "the put", f.send(http.MethodPut, put, watchBody), http.StatusNoContent)
			wantStatus(t, "the delete", f.do(f.signed(t, alice(), http.MethodDelete, "/watch/v1/saved-1", "")),
				http.StatusNoContent)

			f.clock.Advance(tc.after)
			wantStatus(t, "the put copied", f.send(http.MethodPut, put, watchBody), http.StatusUnauthorized)
			if _, _, found := f.store.Get(watch.Key{Owner: alice().PublicKey(), ID: "saved-1"}); found {
				t.Error("a put copied brought back the watch its owner deleted")
			}
		})
	}
}

// TestAProfileReadAgainNeverLetsACopyPass: no profile read while the matcher runs can lengthen how long a credential
// passes, which would let through a copy of one taken and forgotten since: the age is the configuration's, so a
// profile that gives one is refused, and the last one that loaded stays in force.
func TestAProfileReadAgainNeverLetsACopyPass(t *testing.T) {
	scope := profileFolder(t, sampleProfile(t), nil)
	hangups := make(chan os.Signal, 1)
	clock := testkit.NewManualClock(time.Unix(testStart, 0))
	profiles, err := reload.Open(scope.Profile, loadProfile(scope), reload.Options{Now: clock.Now, Signals: hangups})
	if err != nil {
		t.Fatal(err)
	}
	f := newAPIFixture(t, watchstore.DefaultLimits(), profiles.Value)
	put := credential(t, alice(), http.MethodPut, testOrigin+"/watch/v1/saved-1", watchBody, f.clock.Now())
	wantStatus(t, "the put", f.send(http.MethodPut, put, watchBody), http.StatusNoContent)
	f.clock.Advance(2 * time.Minute)
	wantStatus(t, "the delete", f.do(f.signed(t, alice(), http.MethodDelete, "/watch/v1/saved-1", "")),
		http.StatusNoContent)

	lengthened := editedProfile(t, `"skew": "1m"`, `"skew": "10m", "credentialAge": "10m"`)
	if err := os.WriteFile(filepath.FromSlash(scope.Profile), []byte(lengthened), 0o600); err != nil {
		t.Fatal(err)
	}
	hangups <- syscall.SIGHUP
	wantStatus(t, "the put copied", f.send(http.MethodPut, put, watchBody), http.StatusUnauthorized)
	if _, _, found := f.store.Get(watch.Key{Owner: alice().PublicKey(), ID: "saved-1"}); found {
		t.Error("a put copied brought back the watch its owner deleted")
	}
}

// TestACredentialIsDatedWithinItsWindow: a credential may be dated as far before the matcher's time as the
// configuration's age, and as far after it as the skew of the profile as it is then, and no further.
func TestACredentialIsDatedWithinItsWindow(t *testing.T) {
	limits := watch.DefaultLimits()
	f := newAPIFixture(t, watchstore.DefaultLimits(), func() profile { return profile{limits: limits} })
	f.api.credentialAge = 90 * time.Second
	for _, tc := range []struct {
		skew, dated time.Duration
		status      int
	}{
		{time.Minute, -91 * time.Second, http.StatusUnauthorized},
		{time.Minute, -90 * time.Second, http.StatusNoContent},
		{time.Minute, time.Minute, http.StatusNoContent},
		{time.Minute, 61 * time.Second, http.StatusUnauthorized},
		{2 * time.Minute, 61 * time.Second, http.StatusNoContent},
	} {
		limits.Skew = tc.skew
		header := credential(t, alice(), http.MethodPut, testOrigin+"/watch/v1/saved-1", watchBody,
			f.clock.Now().Add(tc.dated))
		wantStatus(t, "a put dated "+tc.dated.String()+" from now, with a skew of "+tc.skew.String(),
			f.send(http.MethodPut, header, watchBody), tc.status)
	}
}

// TestTheAPIRefuses: each request the API can't take is refused with the status the kit's registrar reads, and
// changes nothing.
func TestTheAPIRefuses(t *testing.T) {
	long := strings.Repeat("a", watch.MaxIDBytes+1)
	tests := []struct {
		name    string
		request func(f *apiFixture) *http.Request
		status  int
		counted string
		header  [2]string // a header the answer must give, and its value
	}{
		{"no credential", func(*apiFixture) *http.Request {
			return httptest.NewRequest(http.MethodPut, "/watch/v1/saved-1", strings.NewReader(watchBody))
		}, http.StatusUnauthorized, "refused.credential", [2]string{"WWW-Authenticate", "Nostr"}},
		{"two credentials", func(f *apiFixture) *http.Request {
			r := f.signed(t, alice(), http.MethodPut, "/watch/v1/saved-1", watchBody)
			r.Header.Add("Authorization", r.Header.Get("Authorization"))
			return r
		}, http.StatusUnauthorized, "refused.credential", [2]string{"WWW-Authenticate", "Nostr"}},
		{"a credential for another server", func(f *apiFixture) *http.Request {
			r := httptest.NewRequest(http.MethodPut, "/watch/v1/saved-1", strings.NewReader(watchBody))
			r.Header.Set("Authorization", credential(t, alice(), http.MethodPut,
				"https://other.example.org/watch/v1/saved-1", watchBody, f.clock.Now()))
			return r
		}, http.StatusUnauthorized, "refused.credential", [2]string{}},
		{"a credential for another method", func(f *apiFixture) *http.Request {
			r := httptest.NewRequest(http.MethodDelete, "/watch/v1/saved-1", nil)
			r.Header.Set("Authorization", credential(t, alice(), http.MethodPut, testOrigin+"/watch/v1/saved-1", "",
				f.clock.Now()))
			return r
		}, http.StatusUnauthorized, "refused.credential", [2]string{}},
		{"a credential for another body", func(f *apiFixture) *http.Request {
			r := f.signed(t, alice(), http.MethodPut, "/watch/v1/saved-1", watchBody)
			r.Body = httptest.NewRequest(http.MethodPut, "/", strings.NewReader(strings.Replace(watchBody, "bikes",
				"lamps", 1))).Body
			return r
		}, http.StatusUnauthorized, "refused.credential", [2]string{}},
		{"a credential dated before the window", func(f *apiFixture) *http.Request {
			r := httptest.NewRequest(http.MethodPut, "/watch/v1/saved-1", strings.NewReader(watchBody))
			r.Header.Set("Authorization", credential(t, alice(), http.MethodPut, testOrigin+"/watch/v1/saved-1",
				watchBody, f.clock.Now().Add(-2*time.Minute)))
			return r
		}, http.StatusUnauthorized, "refused.credential", [2]string{}},
		{"a body larger than the API takes", func(f *apiFixture) *http.Request {
			return f.signed(t, alice(), http.MethodPut, "/watch/v1/saved-1", strings.Repeat(" ", 4097)+watchBody)
		}, http.StatusRequestEntityTooLarge, "refused.size", [2]string{}},
		{"a body no watch reads from", func(f *apiFixture) *http.Request {
			return f.signed(t, alice(), http.MethodPut, "/watch/v1/saved-1",
				strings.Replace(watchBody, `"tdr1v","tdr1y"`, "", 1))
		}, http.StatusBadRequest, "refused.body", [2]string{}},
		{"an ID that isn't UTF-8", func(f *apiFixture) *http.Request {
			return f.signed(t, alice(), http.MethodPut, "/watch/v1/saved%FF", watchBody)
		}, http.StatusBadRequest, "refused.body", [2]string{}},
		{"an ID longer than a watch's", func(f *apiFixture) *http.Request {
			return f.signed(t, alice(), http.MethodPut, "/watch/v1/"+long, watchBody)
		}, http.StatusBadRequest, "refused.body", [2]string{}},
		{"an ID that doesn't decode", func(f *apiFixture) *http.Request {
			// net/http refuses such a target itself; a request that reaches the API with one is refused all the same.
			r := f.signed(t, alice(), http.MethodPut, "/watch/v1/saved-1", watchBody)
			r.RequestURI = "/watch/v1/saved%2"
			return r
		}, http.StatusNotFound, "refused.request", [2]string{}},
		{"a delete with a body", func(f *apiFixture) *http.Request {
			return f.signed(t, alice(), http.MethodDelete, "/watch/v1/saved-1", watchBody)
		}, http.StatusBadRequest, "refused.body", [2]string{}},
		{"two path segments", func(f *apiFixture) *http.Request {
			return f.signed(t, alice(), http.MethodPut, "/watch/v1/saved/1", watchBody)
		}, http.StatusNotFound, "refused.request", [2]string{}},
		{"no ID", func(f *apiFixture) *http.Request {
			return f.signed(t, alice(), http.MethodPut, "/watch/v1/", watchBody)
		}, http.StatusNotFound, "refused.request", [2]string{}},
		{"another path", func(f *apiFixture) *http.Request {
			return f.signed(t, alice(), http.MethodPut, "/watch/v2/saved-1", watchBody)
		}, http.StatusNotFound, "refused.request", [2]string{}},
		{"a query", func(f *apiFixture) *http.Request {
			return f.signed(t, alice(), http.MethodPut, "/watch/v1/saved-1?as=bob", watchBody)
		}, http.StatusNotFound, "refused.request", [2]string{}},
		{"a request target with its origin", func(f *apiFixture) *http.Request {
			return f.signed(t, alice(), http.MethodPut, testOrigin+"/watch/v1/saved-1", watchBody)
		}, http.StatusNotFound, "refused.request", [2]string{}},
		{"another method", func(f *apiFixture) *http.Request {
			return f.signed(t, alice(), http.MethodGet, "/watch/v1/saved-1", "")
		}, http.StatusMethodNotAllowed, "refused.request", [2]string{"Allow", "PUT, DELETE"}},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			f := newAPIFixture(t, watchstore.DefaultLimits(), nil)
			answer := f.do(tc.request(f))
			wantStatus(t, "the request", answer, tc.status)
			if tc.header[0] != "" && answer.Header().Get(tc.header[0]) != tc.header[1] {
				t.Errorf("the answer's %s is %q, want %q", tc.header[0], answer.Header().Get(tc.header[0]),
					tc.header[1])
			}
			if answer.Header().Get("X-Content-Type-Options") != "nosniff" ||
				answer.Header().Get("Cache-Control") != "no-store" {
				t.Errorf("the answer's headers are %v, want nosniff and no-store", answer.Header())
			}
			if strings.Contains(answer.Body.String(), "tdr1") || strings.Contains(answer.Body.String(), "+/8AAQ==") {
				t.Errorf("the answer %q repeats the request", answer.Body.String())
			}
			if !slices.Equal(f.counted, []string{tc.counted}) {
				t.Errorf("counted %v, want %s", f.counted, tc.counted)
			}
			if len(f.told) > 0 {
				t.Errorf("a refused request told of %v", f.told)
			}
			if _, _, found := f.store.Get(watch.Key{Owner: alice().PublicKey(), ID: "saved-1"}); found {
				t.Error("a refused request put a watch")
			}
		})
	}
}

// TestABodyRefusalNamesItsField: a body the API refuses is answered with where it breaks a rule, as package watch
// names it, and never with what it holds there.
func TestABodyRefusalNamesItsField(t *testing.T) {
	f := newAPIFixture(t, watchstore.DefaultLimits(), nil)
	body := strings.Replace(watchBody, `"tdr1v"`, `"TDR1V"`, 1)
	answer := f.do(f.signed(t, alice(), http.MethodPut, "/watch/v1/saved-1", body))
	wantStatus(t, "the put", answer, http.StatusBadRequest)
	if text := answer.Body.String(); !strings.Contains(text, "$.cells[0]") || strings.Contains(text, "TDR1V") {
		t.Errorf("the answer is %q, want one that names $.cells[0] and not its value", text)
	}
}

// TestTheStoresBoundsAreAnswered: an owner that keeps as many watches as it may is refused a new one with 403, which
// the registrar doesn't try again, and a store that keeps as many as it may refuses a new one with 503, which it
// does; a watch put again still is.
func TestTheStoresBoundsAreAnswered(t *testing.T) {
	f := newAPIFixture(t, watchstore.Limits{MaxPerOwner: 2, MaxWatches: 3}, nil)
	for _, put := range []struct {
		owner  nostrtest.Signer
		id     string
		status int
	}{
		{alice(), "saved-1", http.StatusNoContent},
		{alice(), "saved-2", http.StatusNoContent},
		{alice(), "saved-3", http.StatusForbidden},
		{alice(), "saved-1", http.StatusNoContent},
		{bob(), "saved-1", http.StatusNoContent},
		{carol(), "saved-1", http.StatusServiceUnavailable},
	} {
		f.clock.Advance(time.Second)
		wantStatus(t, put.id, f.do(f.signed(t, put.owner, http.MethodPut, "/watch/v1/"+put.id, watchBody)), put.status)
	}
	want := []string{"watches.put", "watches.put", "refused.owner", "watches.put", "watches.put", "refused.full"}
	if !slices.Equal(f.counted, want) {
		t.Errorf("counted %v, want %v", f.counted, want)
	}
}

// TestTheKitsRequestsAreTaken: each request the kit's registrar sends, as its vectors give it, is taken: a
// registration is kept under the ID its path's one segment percent-encodes, with the body as sent, and a removal of
// it is done.
func TestTheKitsRequestsAreTaken(t *testing.T) {
	type input struct {
		Operation          string   `json:"operation"`
		ID                 string   `json:"id"`
		Cells              []string `json:"cells"`
		Topics             []string `json:"topics"`
		Labels             []string `json:"labels"`
		LabelNamespace     string   `json:"labelNamespace"`
		Kinds              []int    `json:"kinds"`
		QuietPeriodSeconds int64    `json:"quietPeriodSeconds"`
		LifetimeSeconds    int64    `json:"lifetimeSeconds"`
		Now                int64    `json:"now"`
		Pass               string   `json:"pass"`
	}
	type expect struct {
		Method      string `json:"method"`
		Path        string `json:"path"`
		ContentType string `json:"contentType"`
		Body        string `json:"body"`
		Refused     bool   `json:"refused"`
	}
	f := newAPIFixture(t, watchstore.DefaultLimits(), nil)
	vectors.Require(t, "area-watch").Run(t, func(t *testing.T, c vectors.Case) {
		var in input
		var want expect
		c.Decode(t, &in, &want)
		if want.Refused {
			return // the kit sends nothing
		}
		f.clock.Advance(time.Second)
		r := f.signed(t, alice(), want.Method, want.Path, want.Body)
		r.Header.Set("Content-Type", want.ContentType)
		wantStatus(t, c.Name, f.do(r), http.StatusNoContent)
		_, _, found := f.store.Get(watch.Key{Owner: alice().PublicKey(), ID: in.ID})
		if found != (in.Operation == "register") {
			t.Errorf("after the %s, the store keeps a watch under the ID: %t", in.Operation, found)
		}
	})
}

// TestEachRequestReadsTheProfileAsItIsThen: the API reads each body with the limits of the profile as it is then, so
// a profile changed while the matcher runs, and read again on SIGHUP, takes effect from the next request.
func TestEachRequestReadsTheProfileAsItIsThen(t *testing.T) {
	scope := profileFolder(t, sampleProfile(t), nil)
	hangups := make(chan os.Signal, 1)
	clock := testkit.NewManualClock(time.Unix(testStart, 0))
	profiles, err := reload.Open(scope.Profile, loadProfile(scope), reload.Options{Now: clock.Now, Signals: hangups})
	if err != nil {
		t.Fatal(err)
	}
	f := newAPIFixture(t, watchstore.DefaultLimits(), profiles.Value)
	wantStatus(t, "the put", f.do(f.signed(t, alice(), http.MethodPut, "/watch/v1/saved-1", watchBody)),
		http.StatusNoContent)

	narrowed := editedProfile(t, `"lengths": [3, 6]`, `"lengths": [6, 6]`)
	if err := os.WriteFile(filepath.FromSlash(scope.Profile), []byte(narrowed), 0o600); err != nil {
		t.Fatal(err)
	}
	hangups <- syscall.SIGHUP
	f.clock.Advance(time.Second)
	wantStatus(t, "the put after the profile changed",
		f.do(f.signed(t, alice(), http.MethodPut, "/watch/v1/saved-2", watchBody)), http.StatusBadRequest)
}
