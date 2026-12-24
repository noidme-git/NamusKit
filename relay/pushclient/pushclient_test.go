package pushclient_test

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/pushclient"
	"github.com/noidme-git/NamusKit/relay/pushenv"
	"github.com/noidme-git/NamusKit/relay/pushenv/pushenvtest"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// start is the time on the tests' clocks when a test begins.
func start() time.Time {
	return time.Date(2026, 12, 24, 9, 0, 0, 0, time.UTC)
}

// labels are the labels of the tests' push relay: test words, which no relay uses.
func labels() pushenv.Labels {
	return pushenv.Labels{Request: []byte("test-push/v1/request"), Answer: []byte("test-push/v1/answer")}
}

// relayKey is the tests' push relay's key, made from a test's words.
func relayKey() pushenvtest.Key {
	return pushenvtest.NewKey(1, "pushclient test relay key")
}

// clock is a manual clock that reports each wait it's asked for, once the wait's timer is set, so a test moves the
// clock on only when the client is waiting on it.
type clock struct {
	*testkit.ManualClock
	waits chan time.Duration
}

// newClock makes a clock that shows start until the test moves it.
func newClock() clock {
	return clock{ManualClock: testkit.NewManualClock(start()), waits: make(chan time.Duration, 64)}
}

// After sets a timer for d on the manual clock, then reports d.
func (c clock) After(d time.Duration) <-chan time.Time {
	fire := c.ManualClock.After(d)
	c.waits <- d
	return fire
}

// received is a request the fake relay took: the bytes posted, how, and what they opened to.
type received struct {
	method, path, contentType string
	body                      []byte
	fields                    map[string]any
}

// reply is how the fake relay answers one request.
type reply struct {
	// status is the HTTP status; at 200 the body is answer sealed for the request.
	status int
	// answer is the JSON sealed in the answer.
	answer string
	// hold holds the request unanswered until the client gives up on it.
	hold bool
}

// fakeRelay is a push relay for the tests: it opens each request with pushenvtest's relay, as a push relay does,
// keeps it, and answers each as its script says, in turn.
type fakeRelay struct {
	server   *httptest.Server
	relay    *pushenvtest.Relay
	script   chan reply
	requests chan received
	closing  chan struct{} // closed as the test ends, so no request is held past it
}

// newFakeRelay starts a fake relay that answers its requests with replies, in turn.
func newFakeRelay(t *testing.T, replies ...reply) *fakeRelay {
	t.Helper()
	f := &fakeRelay{
		relay:    pushenvtest.NewRelay(labels(), relayKey()),
		script:   make(chan reply, len(replies)),
		requests: make(chan received, 64),
		closing:  make(chan struct{}),
	}
	for _, r := range replies {
		f.script <- r
	}
	f.server = httptest.NewServer(http.HandlerFunc(f.serve))
	t.Cleanup(f.server.Close)
	t.Cleanup(func() { close(f.closing) })
	return f
}

// serve takes one request, opens it, and answers it as the script's next reply says.
func (f *fakeRelay) serve(w http.ResponseWriter, r *http.Request) {
	body, _ := io.ReadAll(r.Body)
	got := received{method: r.Method, path: r.URL.Path, contentType: r.Header.Get("Content-Type"), body: body}
	opened, err := f.relay.Open(body)
	if err == nil {
		_ = json.Unmarshal(opened.JSON, &got.fields)
	}
	f.requests <- got
	next := <-f.script
	if next.hold {
		select {
		case <-r.Context().Done():
		case <-f.closing:
		}
		return
	}
	if next.status != http.StatusOK || err != nil {
		w.WriteHeader(next.status)
		return
	}
	var id pushenv.RequestID
	text, _ := got.fields["id"].(string)
	decoded, _ := base64.RawURLEncoding.DecodeString(text)
	copy(id[:], decoded)
	sealed, err := opened.SealAnswer([]byte(next.answer), id, testkit.Random("pushclient test answers"))
	if err != nil {
		w.WriteHeader(http.StatusInternalServerError)
		return
	}
	w.Header().Set("Content-Type", "application/octet-stream")
	_, _ = w.Write(sealed)
}

// newClient makes a client of the fake relay's at path, failing the test if it can't.
func newClient(t *testing.T, f *fakeRelay, c clock, opts pushclient.Options) *pushclient.Client {
	t.Helper()
	opts.URL = f.server.URL + "/push/v1"
	opts.Key = relayKey().ServerKey()
	opts.Labels = labels()
	opts.Clock = c
	if opts.Random == nil {
		opts.Random = testkit.Random("pushclient test ids")
	}
	opts.Transport = f.server.Client().Transport
	client, err := pushclient.New(opts)
	if err != nil {
		t.Fatal(err)
	}
	return client
}

// firstID is the request ID a client given testkit.Random(seed) makes first: the first 16 bytes it reads.
func firstID(seed string) string {
	var id [16]byte
	_, _ = io.ReadFull(testkit.Random(seed), id[:])
	return base64.RawURLEncoding.EncodeToString(id[:])
}

func TestSendPostsASealedRequestAndOpensItsAnswer(t *testing.T) {
	relay := newFakeRelay(t, reply{status: http.StatusOK, answer: `{"result":"taken"}`})
	client := newClient(t, relay, newClock(), pushclient.Options{})

	answer, err := client.Send(context.Background(), "push", map[string]any{
		"to": map[string]any{"pass": "cGFzcw"}, "t": "message",
		"op": "a caller's op", "id": "a caller's id", "ts": 1, // the client sets these over the caller's
	})
	if err != nil {
		t.Fatal(err)
	}
	if string(answer) != `{"result":"taken"}` {
		t.Errorf("answer %q, want the relay's JSON", answer)
	}
	got := <-relay.requests
	if got.method != http.MethodPost || got.path != "/push/v1" || got.contentType != "application/octet-stream" {
		t.Errorf("a %s to %s as %q, want a POST to /push/v1 as application/octet-stream", got.method, got.path,
			got.contentType)
	}
	if len(got.body) != pushenv.RequestSize {
		t.Errorf("a body of %d bytes, want %d", len(got.body), pushenv.RequestSize)
	}
	want := map[string]any{
		"id": firstID("pushclient test ids"), "ts": float64(start().Unix()), "op": "push",
		"to": map[string]any{"pass": "cGFzcw"}, "t": "message",
	}
	if !equalJSON(got.fields, want) {
		t.Errorf("the request opened to %v, want %v", got.fields, want)
	}
}

func TestATryEndsAtItsTimeLimitOnTheClock(t *testing.T) {
	relay := newFakeRelay(t, reply{hold: true})
	c := newClock()
	client := newClient(t, relay, c, pushclient.Options{Timeout: 5 * time.Second, Tries: 1})
	done := make(chan error, 1)
	go func() {
		_, err := client.Send(context.Background(), "hello", nil)
		done <- err
	}()

	<-relay.requests
	if got := <-c.waits; got != 5*time.Second {
		t.Errorf("the try waits %v for its answer, want the time limit, 5s", got)
	}
	select {
	case err := <-done:
		t.Fatalf("Send returned %v while the relay held the request, before the time limit", err)
	default:
	}
	c.Advance(5 * time.Second)
	if err := <-done; !errors.Is(err, pushclient.ErrNoAnswer) {
		t.Errorf("got %v, want ErrNoAnswer", err)
	}
}

// equalJSON reports whether two decoded JSON values are the same.
func equalJSON(a, b any) bool {
	left, _ := json.Marshal(a)
	right, _ := json.Marshal(b)
	return bytes.Equal(left, right)
}
