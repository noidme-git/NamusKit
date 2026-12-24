package pushclient_test

import (
	"context"
	"encoding/base64"
	"encoding/hex"
	"io"
	"net/http"
	"net/url"
	"slices"
	"strings"
	"sync"
	"testing"

	"github.com/noidme-git/NamusKit/relay/pushclient"
	"github.com/noidme-git/NamusKit/relay/pushenv"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// capture is a log that keeps every line it takes.
type capture struct {
	lock  sync.Mutex
	lines []string
}

// take keeps a line.
func (c *capture) take(line string) {
	c.lock.Lock()
	defer c.lock.Unlock()
	c.lines = append(c.lines, line)
}

// all is every line taken so far.
func (c *capture) all() []string {
	c.lock.Lock()
	defer c.lock.Unlock()
	return slices.Clone(c.lines)
}

// secret is test bytes made from words: a pass, a key or a proof, as a request to a push relay may carry them.
func secret(size int, words string) []byte {
	out := make([]byte, size)
	_, _ = io.ReadFull(testkit.Random(words), out)
	return out
}

// TestLogsHoldCountsOnly drives one client through every way a request ends, with a request that carries a pass, the
// key a public pass is bound to and a stranger's proof, as a push through a public pass does. Its lines hold try
// counts, statuses, waits and fixed words: never the pass, the key or the proof, a request's ID or JSON, the
// relay's URL, labels or key, or anything of an answer. A request answered at its first try writes no line, so the
// log doesn't date each push.
func TestLogsHoldCountsOnly(t *testing.T) {
	pass := base64.RawURLEncoding.EncodeToString(secret(256, "a pass"))
	boundKey := hex.EncodeToString(secret(32, "a bound key"))
	proof := hex.EncodeToString(secret(32, "a proof"))
	fields := map[string]any{"t": "message", "to": map[string]any{"pass": pass}, "key": boundKey, "proof": proof}
	answer := `{"result":"gone","token":"alert"}`
	relay := newFakeRelay(t,
		reply{status: http.StatusServiceUnavailable}, reply{status: http.StatusOK, answer: answer},
		reply{status: http.StatusOK, answer: answer},
		reply{status: http.StatusBadRequest},
		reply{status: http.StatusOK, raw: make([]byte, pushenv.AnswerSize)},
		reply{hold: true}, reply{status: http.StatusBadGateway}, reply{hold: true},
		reply{status: http.StatusServiceUnavailable},
	)
	c := newClock()
	log := &capture{}
	client := newClient(t, relay, c, pushclient.Options{Timeout: testTimeout, Tries: 3, Wait: testWait, Log: log.take})

	var requests []received
	for _, replies := range [][]reply{
		{{status: http.StatusServiceUnavailable}, {status: http.StatusOK}},
		{{status: http.StatusOK}},
		{{status: http.StatusBadRequest}},
		{{status: http.StatusOK}},
		{{hold: true}, {status: http.StatusBadGateway}, {hold: true}},
	} {
		requests = append(requests, drive(t, relay, c, client, fields, replies).requests...)
	}
	_, _ = client.Send(context.Background(), "push", map[string]any{"to": map[string]any{
		"pass": pass + strings.Repeat("A", pushenv.MaxRequestJSON)}})
	_, _ = client.Send(context.Background(), "push", map[string]any{"proof": proof, "t": make(chan int)})
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan struct{})
	go func() {
		defer close(done)
		_, _ = client.Send(ctx, "push", fields)
	}()
	<-c.waits
	requests = append(requests, <-relay.requests)
	<-c.waits
	cancel()
	<-done

	got := log.all()
	want := []string{
		"pushclient: try 1 of 3 had no answer (status 503); trying again in 1s",
		"pushclient: answered at try 2 of 3",
		"pushclient: refused at try 1 of 3 (status 400)",
		"pushclient: an answer that doesn't open, at try 1 of 3",
		"pushclient: try 1 of 3 had no answer (timed out); trying again in 1s",
		"pushclient: try 2 of 3 had no answer (status 502); trying again in 2s",
		"pushclient: no answer after 3 tries (timed out)",
		"pushclient: sent nothing (a request longer than the format holds)",
		"pushclient: sent nothing (fields that make no JSON)",
		"pushclient: try 1 of 3 had no answer (status 503); trying again in 1s",
		"pushclient: stopped after try 1 of 3 (its context ended)",
	}
	if !slices.Equal(got, want) {
		t.Errorf("the log holds\n\t%s\nwant\n\t%s", strings.Join(got, "\n\t"), strings.Join(want, "\n\t"))
	}

	server, err := url.Parse(relay.server.URL)
	if err != nil {
		t.Fatal(err)
	}
	relayPublic := relayKey().ServerKey().Key
	never := map[string]string{
		"the pass": pass, "the pass's first bytes": pass[:16],
		"the bound key": boundKey, "the bound key's first bytes": boundKey[:16],
		"the proof": proof, "the proof's first bytes": proof[:16],
		"the relay's host": server.Host, "the relay's path": "/push/v1",
		"the request label": string(labels().Request), "the answer label": string(labels().Answer),
		"the relay's key":     hex.EncodeToString(relayPublic[:]),
		"the answer's result": "gone", "the answer's token": "alert", "the template": "message",
	}
	for index, r := range requests {
		id, _ := r.fields["id"].(string)
		never["a request's ID "+string(rune('a'+index))] = id
	}
	for _, line := range got {
		for what, text := range never {
			if text != "" && strings.Contains(line, text) {
				t.Errorf("a line holds %s: %q", what, line)
			}
		}
	}
}
