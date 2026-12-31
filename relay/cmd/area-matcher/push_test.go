package main

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"io"
	"maps"
	"net/http"
	"net/http/httptest"
	"reflect"
	"sync"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/pushclient"
	"github.com/noidme-git/NamusKit/relay/pushenv"
	"github.com/noidme-git/NamusKit/relay/pushenv/pushenvtest"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/watch"
)

// lampsAlertID is the alert ID of alice's watch of lamps, whose ID is "lamps": worked out apart from the matcher, from
// watch.AlertID's definition, as the watch package's test is.
const lampsAlertID = "3-C4H2gJqFqDdhensaEOPg"

// reply is how the fake push relay answers a request: with status, and for 200 the answer sealed for the request, or
// raw bytes that aren't, when raw is set.
type reply struct {
	status int
	answer string
	raw    bool
}

// taken is the answer of a push relay that took a push.
var taken = reply{status: http.StatusOK, answer: `{"result":"taken"}`}

// fakePushRelay is a push relay for the tests: it opens each request with pushenvtest's relay, as a push relay does,
// with the key and the labels a test's profile names, keeps its fields, and answers each as its reply says. A request
// that doesn't open is answered 400 and kept as no fields.
type fakePushRelay struct {
	server   *httptest.Server
	relay    *pushenvtest.Relay
	lock     sync.Mutex
	reply    reply
	requests chan map[string]any
}

// newFakePushRelay starts a fake push relay that answers each request with r.
func newFakePushRelay(t *testing.T, r reply) *fakePushRelay {
	t.Helper()
	f := &fakePushRelay{relay: pushenvtest.NewRelay(testLabels(), pushenvtest.NewKey(1, "area matcher tests")),
		reply: r, requests: make(chan map[string]any, 64)}
	f.server = httptest.NewServer(f)
	t.Cleanup(f.server.Close)
	return f
}

// answering makes the relay answer each later request with r.
func (f *fakePushRelay) answering(r reply) {
	f.lock.Lock()
	defer f.lock.Unlock()
	f.reply = r
}

// ServeHTTP opens one request, keeps its fields and answers it.
func (f *fakePushRelay) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	body, _ := io.ReadAll(r.Body)
	opened, err := f.relay.Open(body)
	var fields map[string]any
	if err == nil {
		err = json.Unmarshal(opened.JSON, &fields)
	}
	f.requests <- fields
	f.lock.Lock()
	next := f.reply
	f.lock.Unlock()
	switch {
	case err != nil:
		w.WriteHeader(http.StatusBadRequest)
		return
	case next.status != http.StatusOK:
		w.WriteHeader(next.status)
		return
	case next.raw:
		_, _ = w.Write([]byte(next.answer))
		return
	}
	var id pushenv.RequestID
	text, _ := fields["id"].(string)
	decoded, _ := base64.RawURLEncoding.DecodeString(text)
	copy(id[:], decoded)
	sealed, err := opened.SealAnswer([]byte(next.answer), id, testkit.Random("area matcher push answers"))
	if err != nil {
		w.WriteHeader(http.StatusInternalServerError)
		return
	}
	_, _ = w.Write(sealed)
}

// sent takes the requests the relay has been sent since it was last asked, each as its fields.
func (f *fakePushRelay) sent() []map[string]any {
	var all []map[string]any
	for {
		select {
		case fields := <-f.requests:
			all = append(all, fields)
		default:
			return all
		}
	}
}

// profileWithPushAt loads the sample profile with its push relay at the fake relay's URL, and files beside it, as
// profileFolder takes them.
func profileWithPushAt(t *testing.T, f *fakePushRelay, files map[string]string) profile {
	t.Helper()
	text := editedProfile(t, `"https://push.example.org/push/v1"`, `"`+f.server.URL+`/push/v1"`)
	loaded, err := readProfileIn(t, profileFolder(t, text, files))
	if err != nil {
		t.Fatal(err)
	}
	return loaded
}

// pushFixture is an intakeFixture's store and counts, with a pusher to a fake push relay, whose profile a test may
// change between pushes.
type pushFixture struct {
	*intakeFixture
	relay   *fakePushRelay
	pusher  *pusher
	lock    sync.Mutex
	current profile
}

func newPushFixture(t *testing.T, r reply) *pushFixture {
	t.Helper()
	f := &pushFixture{intakeFixture: newIntakeFixture(t), relay: newFakePushRelay(t, r)}
	f.current = profileWithPushAt(t, f.relay, nil)
	f.pusher = f.newPusher()
	return f
}

// newPusher makes a pusher of the fixture's store to its push relay, through the profile as it is when each alert
// goes, as the matcher makes it, trying each push once.
func (f *pushFixture) newPusher() *pusher {
	return newPusher(f.store, f.profile, pushclient.Options{Clock: f.clock, Tries: 1,
		Random: testkit.Random("area matcher push ids"), Transport: f.relay.server.Client().Transport}, f.count)
}

// profile is the profile as it is now.
func (f *pushFixture) profile() profile {
	f.lock.Lock()
	defer f.lock.Unlock()
	return f.current
}

// use makes p the profile from now on.
func (f *pushFixture) use(p profile) {
	f.lock.Lock()
	defer f.lock.Unlock()
	f.current = p
}

// lamps is the key of alice's watch of lamps, which the fixture's store keeps.
func lamps() watch.Key {
	return watch.Key{Owner: alice().PublicKey(), ID: "lamps"}
}

// TestAnAlertIsOneSealedRequestToTheWatchsPass: an alert is one request, sealed to the push relay's key under its
// labels, that pushes the profile's template to the pass the watch holds, with the template's values, the watch's
// alert ID and the count, and a collapse ID, the alert ID too, as the template asks one, so a newer alert of the
// watch replaces the older on the device. The push relay's answer that it took the push is counted.
func TestAnAlertIsOneSealedRequestToTheWatchsPass(t *testing.T) {
	f := newPushFixture(t, taken)
	f.pusher.push(context.Background(), alert{key: lamps(), count: 3})
	sent := f.relay.sent()
	if len(sent) != 1 || sent[0] == nil {
		t.Fatalf("the push relay was sent %v, want one request that opens", sent)
	}
	got := sent[0]
	id, _ := got["id"].(string)
	if decoded, err := base64.RawURLEncoding.DecodeString(id); err != nil || len(decoded) != 16 {
		t.Errorf("the request's ID is %q, want 16 bytes in base64url", id)
	}
	delete(got, "id")
	want := map[string]any{
		"op":     "push",
		"ts":     float64(testStart),
		"to":     map[string]any{"pass": base64.RawURLEncoding.EncodeToString([]byte{1})},
		"t":      "area.match",
		"cid":    lampsAlertID,
		"values": map[string]any{"watch": lampsAlertID, "count": float64(3)},
	}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("the request is\n%v\nwant\n%v", got, want)
	}
	if counted := f.counts(); !maps.Equal(counted, map[string]int{countTaken: 1}) {
		t.Errorf("counted %v, want the push taken", counted)
	}
}

// TestAPushIsCountedAsItEnds: each push is counted by how it ended: as the push relay answered it, or as the request
// failed: refused, unanswered, or answered with what isn't its sealed answer.
func TestAPushIsCountedAsItEnds(t *testing.T) {
	tests := []struct {
		name    string
		reply   reply
		counted string
	}{
		{"taken", taken, countTaken},
		{"a pass the push relay no longer serves", reply{status: http.StatusOK, answer: `{"result":"gone"}`},
			countGone},
		{"a pass pushed to too often", reply{status: http.StatusOK, answer: `{"result":"wait","after":60}`},
			countWait},
		{"another answer", reply{status: http.StatusOK, answer: `{"result":"full"}`}, countOtherAnswer},
		{"an answer with no result", reply{status: http.StatusOK, answer: `[]`}, countOtherAnswer},
		{"refused", reply{status: http.StatusBadRequest}, countRefused},
		{"unanswered", reply{status: http.StatusServiceUnavailable}, countUnanswered},
		{"an answer that isn't sealed for the request", reply{status: http.StatusOK, answer: "taken", raw: true},
			countFailed},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			f := newPushFixture(t, test.reply)
			f.pusher.push(context.Background(), alert{key: lamps(), count: 1})
			if counted := f.counts(); !maps.Equal(counted, map[string]int{test.counted: 1}) {
				t.Errorf("counted %v, want %s", counted, test.counted)
			}
		})
	}
}

// TestAnAlertGoesWhereTheWatchAndTheProfileSayWhenItGoes: an alert goes to the pass the watch holds when it goes, as
// after its device put it again with another, through the push relay the profile names then; and an alert of a watch
// deleted before it goes sends nothing, and is counted.
func TestAnAlertGoesWhereTheWatchAndTheProfileSayWhenItGoes(t *testing.T) {
	f := newPushFixture(t, taken)
	again, _, found := f.store.Get(lamps())
	if !found {
		t.Fatal("the fixture keeps no watch of lamps")
	}
	again.Pass = []byte{2}
	if err := f.store.Put(lamps(), again); err != nil {
		t.Fatal(err)
	}
	moved := newFakePushRelay(t, taken)
	f.use(profileWithPushAt(t, moved, nil))
	f.pusher.push(context.Background(), alert{key: lamps(), count: 1})
	if sent := f.relay.sent(); len(sent) != 0 {
		t.Errorf("the push relay the profile named before was sent %v, want nothing", sent)
	}
	sent := moved.sent()
	if len(sent) != 1 || !reflect.DeepEqual(sent[0]["to"], map[string]any{"pass": "Ag"}) {
		t.Fatalf("the push relay the profile names was sent %v, want one request to the watch's new pass", sent)
	}

	if err := f.store.Delete(lamps()); err != nil {
		t.Fatal(err)
	}
	f.pusher.push(context.Background(), alert{key: lamps(), count: 1})
	if sent := moved.sent(); len(sent) != 0 {
		t.Errorf("an alert of a deleted watch sent %v, want nothing", sent)
	}
	if counted := f.counts(); !maps.Equal(counted, map[string]int{countTaken: 1, countAlertsEnded: 1}) {
		t.Errorf("counted %v, want one push taken and one alert of a watch that ended", counted)
	}
}

// TestAnAlertAsksForACollapseIDAsItsTemplateSays: a template that takes a collapse ID a request asks for, with a
// prefix, is asked for its prefix and the watch's alert ID; one with its own collapse ID, or none, is asked for none.
func TestAnAlertAsksForACollapseIDAsItsTemplateSays(t *testing.T) {
	tests := []struct {
		name     string
		collapse string
		want     any
	}{
		{"a prefix", `"collapse": {"rule": "asked", "prefix": "area-"}`, "area-" + lampsAlertID},
		{"the template's own", `"collapse": {"rule": "server", "id": "area"}`, nil},
		{"none", `"collapse": {"rule": "none"}`, nil},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			f := newPushFixture(t, taken)
			set := setWithAreaMatchRules(t, `"thread": {"rule": "server", "id": "alerts"}, `+test.collapse)
			f.use(profileWithPushAt(t, f.relay, map[string]string{"listings.json": set}))
			f.pusher.push(context.Background(), alert{key: lamps(), count: 1})
			sent := f.relay.sent()
			if len(sent) != 1 || sent[0]["cid"] != test.want {
				t.Errorf("the push relay was sent %v, want one request whose collapse ID is %v", sent, test.want)
			}
		})
	}
}

// TestAFullQueueDropsAnAlert: alerts wait in the queue for a pusher, without holding up whoever queues them; one that
// finds the queue full is dropped and counted, and those queued are pushed in turn.
func TestAFullQueueDropsAnAlert(t *testing.T) {
	f := newPushFixture(t, taken)
	queue := newPushQueue(1, f.count)
	queue.send(alert{key: lamps(), count: 2})
	queue.send(alert{key: lamps(), count: 5})
	if counted := f.counts(); !maps.Equal(counted, map[string]int{countAlertsDropped: 1}) {
		t.Fatalf("counted %v, want one alert dropped", counted)
	}
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan struct{})
	go func() {
		defer close(done)
		queue.drain(ctx, f.pusher)
	}()
	select {
	case fields := <-f.relay.requests:
		values, _ := fields["values"].(map[string]any)
		if values["count"] != float64(2) {
			t.Errorf("the push relay was sent %v, want the alert queued first", fields)
		}
	case <-time.After(10 * time.Second):
		t.Fatal("the alert queued was never pushed")
	}
	cancel()
	<-done
	if sent := f.relay.sent(); len(sent) != 0 {
		t.Errorf("the push relay was sent %v besides, want nothing", sent)
	}
}
