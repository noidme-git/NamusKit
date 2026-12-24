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
	"slices"
	"strings"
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
	// location is where a redirect sends the client.
	location string
	// raw, at 200, is the body in place of a sealed answer.
	raw []byte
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
	if next.location != "" {
		w.Header().Set("Location", next.location)
	}
	if next.status != http.StatusOK || next.raw != nil || err != nil {
		w.WriteHeader(next.status)
		_, _ = w.Write(next.raw)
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

// The options the retry tests' clients take.
const (
	testTimeout = 5 * time.Second
	testWait    = time.Second
)

// sent is what came of a request a test drove: what Send gave, the requests the relay took, and the waits before
// each try again.
type sent struct {
	answer   []byte
	err      error
	requests []received
	waits    []time.Duration
}

// drive has client send a request of fields while it moves the clock as each try needs: on past the time limit of a
// try the relay holds, and on past each wait before a try again. replies are the relay's script for this request's
// tries, in turn, which drive reads to know how many tries there are and which the relay holds.
func drive(t *testing.T, relay *fakeRelay, c clock, client *pushclient.Client, fields map[string]any,
	replies []reply) sent {
	t.Helper()
	var out sent
	done := make(chan struct{})
	go func() {
		defer close(done)
		out.answer, out.err = client.Send(context.Background(), "push", fields)
	}()
	var requests []received
	var waits []time.Duration
	for index, r := range replies {
		if got := <-c.waits; got != testTimeout {
			t.Errorf("try %d waits %v for its answer, want the time limit, %v", index+1, got, testTimeout)
		}
		got := <-relay.requests
		if ts, _ := got.fields["ts"].(float64); int64(ts) != c.Now().Unix() {
			t.Errorf("try %d is stamped %v, want the clock's time at the try, %v", index+1, int64(ts), c.Now().Unix())
		}
		requests = append(requests, got)
		if r.hold {
			c.Advance(testTimeout)
		}
		if index < len(replies)-1 {
			wait := <-c.waits
			waits = append(waits, wait)
			c.Advance(wait)
		}
	}
	<-done
	select {
	case extra := <-relay.requests:
		t.Errorf("the relay took a request after the last: %s %s", extra.method, extra.path)
	default:
	}
	out.requests, out.waits = requests, waits
	return out
}

func TestSendTriesAgainOnTheClock(t *testing.T) {
	answered := reply{status: http.StatusOK, answer: `{"result":"taken"}`}
	tests := []struct {
		name      string
		replies   []reply
		wantWaits []time.Duration
		wantErr   error
	}{
		{"a busy relay, then an answer", []reply{{status: http.StatusServiceUnavailable}, answered},
			[]time.Duration{testWait}, nil},
		{"too many requests, then an answer", []reply{{status: http.StatusTooManyRequests}, answered},
			[]time.Duration{testWait}, nil},
		{"a relay that fails twice, then an answer", []reply{{status: http.StatusInternalServerError},
			{status: http.StatusBadGateway}, answered}, []time.Duration{testWait, 2 * testWait}, nil},
		{"a try held past its time limit, then an answer", []reply{{hold: true}, answered},
			[]time.Duration{testWait}, nil},
		{"no answer at any try", []reply{{status: http.StatusServiceUnavailable},
			{status: http.StatusGatewayTimeout}, {hold: true}}, []time.Duration{testWait, 2 * testWait},
			pushclient.ErrNoAnswer},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			relay := newFakeRelay(t, test.replies...)
			c := newClock()
			client := newClient(t, relay, c, pushclient.Options{Timeout: testTimeout, Tries: 3, Wait: testWait})

			out := drive(t, relay, c, client, map[string]any{"t": "message"}, test.replies)
			if !errors.Is(out.err, test.wantErr) {
				t.Fatalf("got %v, want %v", out.err, test.wantErr)
			}
			if out.err == nil && string(out.answer) != `{"result":"taken"}` {
				t.Errorf("answer %q, want the relay's JSON", out.answer)
			}
			if !slices.Equal(out.waits, test.wantWaits) {
				t.Errorf("waited %v before the tries again, want %v", out.waits, test.wantWaits)
			}
			requests := out.requests
			for index, r := range requests[1:] {
				if r.fields["id"] != requests[0].fields["id"] {
					t.Errorf("try %d carries the ID %v, want the first try's, %v", index+2, r.fields["id"],
						requests[0].fields["id"])
				}
				if bytes.Equal(r.body, requests[index].body) {
					t.Errorf("try %d posts the bytes try %d did, want a seal of its own", index+2, index+1)
				}
			}
		})
	}
}

func TestSendDoesNotTryAgainWhatAgainWouldNotChange(t *testing.T) {
	tests := []struct {
		name    string
		reply   reply
		wantErr error
	}{
		{"a refusal", reply{status: http.StatusBadRequest}, pushclient.ErrRefused},
		{"no such path", reply{status: http.StatusNotFound}, pushclient.ErrRefused},
		{"a redirect, which the client doesn't follow", reply{status: http.StatusTemporaryRedirect,
			location: "/elsewhere"}, pushclient.ErrRefused},
		{"an answer that doesn't open", reply{status: http.StatusOK, raw: make([]byte, pushenv.AnswerSize)},
			pushenv.ErrAnswer},
		{"an answer of another size", reply{status: http.StatusOK, raw: []byte("<html></html>")}, pushenv.ErrAnswer},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			relay := newFakeRelay(t, test.reply)
			c := newClock()
			client := newClient(t, relay, c, pushclient.Options{Timeout: testTimeout, Tries: 3, Wait: testWait})

			out := drive(t, relay, c, client, map[string]any{"t": "message"}, []reply{test.reply})
			if !errors.Is(out.err, test.wantErr) {
				t.Errorf("got %v, want %v", out.err, test.wantErr)
			}
			if len(out.requests) != 1 || out.requests[0].path != "/push/v1" {
				t.Errorf("the relay took %d requests, want the one to /push/v1", len(out.requests))
			}
		})
	}
}

func TestSendStopsWhenItsContextEnds(t *testing.T) {
	relay := newFakeRelay(t, reply{status: http.StatusServiceUnavailable})
	c := newClock()
	client := newClient(t, relay, c, pushclient.Options{Timeout: testTimeout, Tries: 3, Wait: testWait})
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	done := make(chan error, 1)
	go func() {
		_, err := client.Send(ctx, "push", nil)
		done <- err
	}()

	<-c.waits // the first try's time limit
	<-relay.requests
	<-c.waits // the wait before a try again
	cancel()
	if err := <-done; !errors.Is(err, context.Canceled) {
		t.Errorf("got %v, want the context's error", err)
	}
	select {
	case <-relay.requests:
		t.Error("the client tried again after its context ended")
	default:
	}
}

func TestNewRefusesOptionsNoClientTakes(t *testing.T) {
	valid := func() pushclient.Options {
		return pushclient.Options{URL: "https://push.example.com/v1", Key: relayKey().ServerKey(), Labels: labels()}
	}
	tests := []struct {
		name   string
		change func(*pushclient.Options)
		want   error
	}{
		{"no URL", func(o *pushclient.Options) { o.URL = "" }, pushclient.ErrOptions},
		{"a relative URL", func(o *pushclient.Options) { o.URL = "/push/v1" }, pushclient.ErrOptions},
		{"a URL with no host", func(o *pushclient.Options) { o.URL = "https:///push/v1" }, pushclient.ErrOptions},
		{"a URL of another scheme", func(o *pushclient.Options) { o.URL = "ftp://push.example.com/v1" },
			pushclient.ErrOptions},
		{"a time limit below zero", func(o *pushclient.Options) { o.Timeout = -time.Second }, pushclient.ErrOptions},
		{"tries below zero", func(o *pushclient.Options) { o.Tries = -1 }, pushclient.ErrOptions},
		{"a wait below zero", func(o *pushclient.Options) { o.Wait = -time.Second }, pushclient.ErrOptions},
		{"no request label", func(o *pushclient.Options) { o.Labels.Request = nil }, pushenv.ErrLabels},
		{"no answer label", func(o *pushclient.Options) { o.Labels.Answer = nil }, pushenv.ErrLabels},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			opts := valid()
			test.change(&opts)
			if _, err := pushclient.New(opts); !errors.Is(err, test.want) {
				t.Errorf("got %v, want %v", err, test.want)
			}
		})
	}
	if _, err := pushclient.New(valid()); err != nil {
		t.Errorf("valid options: got %v, want a client", err)
	}
}

func TestSendSendsNothingTheFormatCannotCarry(t *testing.T) {
	tests := []struct {
		name   string
		fields map[string]any
		want   error
	}{
		{"fields that make no JSON", map[string]any{"t": make(chan int)}, pushclient.ErrFields},
		{"fields longer than the format holds", map[string]any{"t": strings.Repeat("a", pushenv.MaxRequestJSON)},
			pushenv.ErrTooLarge},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			relay := newFakeRelay(t)
			client := newClient(t, relay, newClock(), pushclient.Options{})
			if _, err := client.Send(context.Background(), "push", test.fields); !errors.Is(err, test.want) {
				t.Errorf("got %v, want %v", err, test.want)
			}
			select {
			case <-relay.requests:
				t.Error("the relay took a request")
			default:
			}
		})
	}
}

// equalJSON reports whether two decoded JSON values are the same.
func equalJSON(a, b any) bool {
	left, _ := json.Marshal(a)
	right, _ := json.Marshal(b)
	return bytes.Equal(left, right)
}
