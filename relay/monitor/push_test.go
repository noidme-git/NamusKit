package monitor_test

import (
	"context"
	"errors"
	"net/http"
	"testing"

	"github.com/noidme-git/NamusKit/relay/monitor"
	"github.com/noidme-git/NamusKit/relay/monitor/monitortest"
	"github.com/noidme-git/NamusKit/relay/pushclient"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

func TestThePushRelaysCanarySendsTheSealedHello(t *testing.T) {
	tests := []struct {
		name      string
		relay     monitortest.PushRelay
		wantWords string
	}{
		{"a push relay that answers ok", monitortest.PushRelay{Status: 200, Answer: `{"result":"ok","ts":1798102800}`}, ""},
		{"one whose clock is off", monitortest.PushRelay{Status: 200, Answer: `{"result":"clock"}`},
			"the push relay answered the hello with clock, not ok"},
		{"a result no alert repeats", monitortest.PushRelay{Status: 200, Answer: `{"result":"Not OK at all"}`},
			"the push relay answered the hello with another result, not ok"},
		{"an answer that isn't JSON", monitortest.PushRelay{Status: 200, Answer: `ok`},
			"the push relay's answer isn't a JSON object"},
		{"one that's down", monitortest.PushRelay{Status: http.StatusServiceUnavailable}, "the push relay didn't answer"},
		{"one that refuses", monitortest.PushRelay{Status: http.StatusForbidden}, "the push relay refused the hello"},
		{"something else in its place", monitortest.PushRelay{Status: 200, Raw: make([]byte, 256)},
			"the push relay's answer doesn't open: it holds another key or labels, or isn't the relay"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			relay := test.relay
			client, err := pushclient.New(pushclient.Options{URL: relay.Serve(t), Key: monitortest.PushKey().ServerKey(),
				Labels: monitortest.PushLabels(), Tries: 1, Clock: newClock(), Random: testkit.Random("monitor test ids")})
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
			if op := <-relay.Ops; op != "hello" {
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
