package monitor_test

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/noidme-git/NamusKit/relay/monitor"
	"github.com/noidme-git/NamusKit/relay/pushclient"
	"github.com/noidme-git/NamusKit/relay/pushenv"
	"github.com/noidme-git/NamusKit/relay/pushenv/pushenvtest"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// pushLabels are the labels of the tests' push relay: test words, which no relay uses.
func pushLabels() pushenv.Labels {
	return pushenv.Labels{Request: []byte("test-push/v1/request"), Answer: []byte("test-push/v1/answer")}
}

// pushKey is the tests' push relay's key, made from a test's words.
func pushKey() pushenvtest.Key {
	return pushenvtest.NewKey(1, "monitor test push relay key")
}

// fakePushRelay is a push relay that opens each request as a push relay does, records its operation, and answers
// with answer sealed for it, or with status alone when status isn't 200, or with raw bytes when raw isn't nil.
type fakePushRelay struct {
	status int
	answer string
	raw    []byte
	ops    chan string
}

// serve serves the push relay on loopback until the test ends, and gives its URL.
func (f *fakePushRelay) serve(t *testing.T) string {
	t.Helper()
	server := httptest.NewServer(f.handler())
	t.Cleanup(server.Close)
	return server.URL + "/push/v1"
}

// handler answers the push relay's requests, at whatever URL it's served.
func (f *fakePushRelay) handler() http.Handler {
	f.ops = make(chan string, 8)
	relay := pushenvtest.NewRelay(pushLabels(), pushKey())
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		body, _ := io.ReadAll(r.Body)
		opened, err := relay.Open(body)
		var fields struct {
			ID string `json:"id"`
			Op string `json:"op"`
		}
		if err != nil || json.Unmarshal(opened.JSON, &fields) != nil {
			w.WriteHeader(http.StatusBadRequest)
			return
		}
		f.ops <- fields.Op
		if f.status != http.StatusOK || f.raw != nil {
			w.WriteHeader(f.status)
			_, _ = w.Write(f.raw)
			return
		}
		var id pushenv.RequestID
		decoded, _ := base64.RawURLEncoding.DecodeString(fields.ID)
		copy(id[:], decoded)
		sealed, err := opened.SealAnswer([]byte(f.answer), id, testkit.Random("monitor test answers"))
		if err != nil {
			w.WriteHeader(http.StatusInternalServerError)
			return
		}
		_, _ = w.Write(sealed)
	})
}

func TestThePushRelaysCanarySendsTheSealedHello(t *testing.T) {
	tests := []struct {
		name      string
		relay     fakePushRelay
		wantWords string
	}{
		{"a push relay that answers ok", fakePushRelay{status: 200, answer: `{"result":"ok","ts":1798102800}`}, ""},
		{"one whose clock is off", fakePushRelay{status: 200, answer: `{"result":"clock"}`},
			"the push relay answered the hello with clock, not ok"},
		{"a result no alert repeats", fakePushRelay{status: 200, answer: `{"result":"Not OK at all"}`},
			"the push relay answered the hello with another result, not ok"},
		{"an answer that isn't JSON", fakePushRelay{status: 200, answer: `ok`},
			"the push relay's answer isn't a JSON object"},
		{"one that's down", fakePushRelay{status: http.StatusServiceUnavailable}, "the push relay didn't answer"},
		{"one that refuses", fakePushRelay{status: http.StatusForbidden}, "the push relay refused the hello"},
		{"something else in its place", fakePushRelay{status: 200, raw: make([]byte, 256)},
			"the push relay's answer doesn't open: it holds another key or labels, or isn't the relay"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			relay := test.relay
			client, err := pushclient.New(pushclient.Options{URL: relay.serve(t), Key: pushKey().ServerKey(),
				Labels: pushLabels(), Tries: 1, Clock: newClock(), Random: testkit.Random("monitor test ids")})
			if err != nil {
				t.Fatal(err)
			}
			hello, err := monitor.Hello("push.hello", client)
			if err != nil {
				t.Fatal(err)
			}
			if got := wordsOf(hello.Check(context.Background())); got != test.wantWords {
				t.Errorf("got %q, want %q", got, test.wantWords)
			}
			if op := <-relay.ops; op != "hello" {
				t.Errorf("sent %q, want hello", op)
			}
		})
	}
}

func TestAHelloCanaryNeedsAClient(t *testing.T) {
	if _, err := monitor.Hello("push.hello", nil); !errors.Is(err, monitor.ErrOptions) {
		t.Errorf("got %v, want ErrOptions", err)
	}
}
