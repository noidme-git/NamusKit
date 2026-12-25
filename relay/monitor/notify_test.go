package monitor_test

import (
	"context"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/contract/contracttest"
	"github.com/noidme-git/NamusKit/relay/monitor"
	"github.com/noidme-git/NamusKit/relay/monitor/monitortest"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/webhook"
	"github.com/noidme-git/NamusKit/relay/wrap"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// roundsAlerts are one round's alerts, as a monitor tells a notifier of them: a canary that fails, and one that
// passes again.
func roundsAlerts() []monitor.Alert {
	return []monitor.Alert{
		{Canary: "relay.nip11", State: monitor.Failing, At: start(), Cause: "the relay's document answered 502"},
		{Canary: "gate.login", State: monitor.Passing, At: start().Add(-every)},
	}
}

// roundsText is roundsAlerts as lines for a person to read.
const roundsText = "relay.nip11 is failing since 2026-12-24 09:00:00 UTC: the relay's document answered 502\n" +
	"gate.login is passing since 2026-12-24 08:55:00 UTC"

func TestAnAlertReadsAsALine(t *testing.T) {
	tests := []struct {
		name  string
		alert monitor.Alert
		want  string
	}{
		{"a canary that fails", monitor.Alert{Canary: "blob.head", State: monitor.Failing, At: start(),
			Cause: "the blob server answered 404"},
			"blob.head is failing since 2026-12-24 09:00:00 UTC: the blob server answered 404"},
		{"a canary that passes again", monitor.Alert{Canary: "blob.head", State: monitor.Passing, At: start()},
			"blob.head is passing since 2026-12-24 09:00:00 UTC"},
		{"a time in another zone", monitor.Alert{Canary: "blob.head", State: monitor.Passing,
			At: start().In(time.FixedZone("UTC+5:30", 19800))},
			"blob.head is passing since 2026-12-24 09:00:00 UTC"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := test.alert.String(); got != test.want {
				t.Errorf("got %q, want %q", got, test.want)
			}
		})
	}
}

// webhookCall is what a webhook's service was sent.
type webhookCall struct {
	method, path, contentType, token string
	body                             string
}

// webhookService serves a webhook on loopback that answers each post with status, and gives its URL and each post.
func webhookService(t *testing.T, status int) (string, <-chan webhookCall) {
	t.Helper()
	calls := make(chan webhookCall, 4)
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		body, _ := io.ReadAll(r.Body)
		calls <- webhookCall{method: r.Method, path: r.URL.Path, contentType: r.Header.Get("Content-Type"),
			token: r.Header.Get("X-Token"), body: string(body)}
		w.Header().Set("Location", "/elsewhere")
		w.WriteHeader(status)
	}))
	t.Cleanup(server.Close)
	return server.URL, calls
}

// postingTo is a Webhook that posts through a webhook at rawURL, with header's headers.
func postingTo(t *testing.T, rawURL string, header http.Header) *monitor.Webhook {
	t.Helper()
	hook, err := webhook.New(rawURL, webhook.Options{Header: header})
	if err != nil {
		t.Fatal(err)
	}
	notifier, err := monitor.NewWebhook(hook)
	if err != nil {
		t.Fatal(err)
	}
	return notifier
}

func TestAWebhookPostsARoundsAlertsAsJSON(t *testing.T) {
	url, calls := webhookService(t, http.StatusOK)
	notifier := postingTo(t, url+"/alerts", http.Header{"X-Token": {"a test token"}})
	if err := notifier.Notify(context.Background(), roundsAlerts()); err != nil {
		t.Fatalf("Notify: %v", err)
	}
	// The service took the post before it answered, and Notify returned after the answer: the post is there now.
	var call webhookCall
	select {
	case call = <-calls:
	default:
		t.Fatal("the service was posted nothing")
	}
	want := webhookCall{method: http.MethodPost, path: "/alerts", contentType: "application/json",
		token: "a test token", body: `{"text":` + monitortest.Quoted(roundsText) + `,"alerts":[` +
			`{"canary":"relay.nip11","state":"failing","at":"2026-12-24T09:00:00Z",` +
			`"cause":"the relay's document answered 502"},` +
			`{"canary":"gate.login","state":"passing","at":"2026-12-24T08:55:00Z"}]}`}
	if call != want {
		t.Errorf("posted\n%+v\nwant\n%+v", call, want)
	}
}

func TestAWebhookFailsWhenItsServiceDoesntTakeTheAlerts(t *testing.T) {
	tests := []struct {
		name       string
		status     int
		wantStatus int // the status the failure gives; zero for none
	}{
		{"a service that takes them, with no content", http.StatusNoContent, 0},
		{"a service that fails", http.StatusInternalServerError, http.StatusInternalServerError},
		{"a redirect, which the webhook doesn't follow", http.StatusFound, http.StatusFound},
		{"a service that refuses the credential", http.StatusUnauthorized, http.StatusUnauthorized},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			url, calls := webhookService(t, test.status)
			err := postingTo(t, url+"/alerts", nil).Notify(context.Background(), roundsAlerts())
			answered, failed := errors.AsType[webhook.StatusError](err)
			switch {
			case test.wantStatus == 0 && err != nil:
				t.Errorf("Notify = %v, want nil", err)
			case test.wantStatus != 0 && (!failed || answered.Status != test.wantStatus):
				t.Errorf("Notify = %v, want the webhook's failure with the status %d", err, test.wantStatus)
			}
			if got := len(calls); got != 1 {
				t.Errorf("the service was posted %d times, want once", got)
			}
		})
	}
}

// A webhook's URL may hold the service's credential, so an error that a webhook fails with holds it nowhere in its
// chain.
func TestAWebhookThatDoesntAnswerFailsWithoutItsURL(t *testing.T) {
	err := postingTo(t, "http://[::1]:1/hooks/a-credential", nil).Notify(context.Background(), roundsAlerts())
	if !errors.Is(err, webhook.ErrNoAnswer) {
		t.Errorf("got %v, want the webhook's failure to answer", err)
	}
	for _, link := range chainOf(err) {
		if strings.Contains(link.Error(), "a-credential") {
			t.Errorf("an error in the chain holds the URL: %v", link)
		}
	}
}

// chainOf is every error err's chain holds, err first: each that Unwrap gives, one or several.
func chainOf(err error) []error {
	if err == nil {
		return nil
	}
	chain := []error{err}
	switch wrapped := err.(type) {
	case interface{ Unwrap() error }:
		chain = append(chain, chainOf(wrapped.Unwrap())...)
	case interface{ Unwrap() []error }:
		for _, each := range wrapped.Unwrap() {
			chain = append(chain, chainOf(each)...)
		}
	}
	return chain
}

// TestNewWebhookNeedsAWebhook: a Webhook posts through package webhook's, which checks the URL it posts to (each URL
// it refuses is in that package's tests); NewWebhook refuses none.
func TestNewWebhookNeedsAWebhook(t *testing.T) {
	if _, err := monitor.NewWebhook(nil); !errors.Is(err, monitor.ErrOptions) {
		t.Errorf("got %v, want ErrOptions", err)
	}
}

// mailboxes are the gift-wrap tests' two mailboxes: the monitor's, which wraps alerts, and the operator's, which
// opens them; each dates its wraps by c. The monitor's seals no more than maxSealed bytes, when that isn't zero.
func mailboxes(c monitor.Clock, maxSealed int) (from, operator *contracttest.Mailbox) {
	return contracttest.NewMailbox("monitor", nil, c.Now, wrap.Options{MaxSealed: maxSealed}),
		contracttest.NewMailbox("operator", nil, c.Now, wrap.Options{})
}

func TestAGiftWrapCarriesARoundsAlertsToTheOperatorsKey(t *testing.T) {
	tests := []struct {
		name      string
		challenge string
		kind      nostr.Kind
		wantKind  nostr.Kind
	}{
		{"a relay that asks for no login", "", 0, monitor.DefaultAlertKind},
		{"a relay that asks for a login", "a challenge", 0, monitor.DefaultAlertKind},
		{"a message of a kind the operator's app reads", "", 1, 1},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			r := monitortest.NewRelay()
			r.Challenge = test.challenge
			r.Serve(t)
			c := testkit.NewManualClock(start())
			from, operator := mailboxes(c, 0)
			notifier, err := monitor.NewGiftWrap(from, operator.PublicKey(), relayOf(r, c), test.kind)
			if err != nil {
				t.Fatal(err)
			}
			if err := notifier.Notify(context.Background(), roundsAlerts()); err != nil {
				t.Fatalf("Notify: %v", err)
			}

			kept := r.Events()
			if len(kept) != 1 || kept[0].Kind != 1059 ||
				!slices.Equal(kept[0].TagValues("p"), []string{operator.PublicKey()}) {
				t.Fatalf("the relay keeps %+v, want one gift wrap to the operator's key", kept)
			}
			opened, err := operator.Unwrap(context.Background(), kept[0])
			if err != nil {
				t.Fatalf("the operator can't open the wrap: %v", err)
			}
			rumor := opened.Rumor
			if opened.Seal.PubKey != from.PublicKey() || rumor.Kind != test.wantKind || rumor.Content != roundsText ||
				rumor.CreatedAt != start().Unix() ||
				!reflect.DeepEqual(rumor.Tags, [][]string{{"p", operator.PublicKey()}}) {
				t.Errorf("the operator read %+v sealed by %s, want the alerts' text from the monitor's key, of kind %d, "+
					"dated now, naming the operator", rumor, opened.Seal.PubKey, test.wantKind)
			}
		})
	}
}

func TestAGiftWrapFailsWhenItsAlertDoesntGo(t *testing.T) {
	tests := []struct {
		name      string
		refusal   string
		maxSealed int
		noRelay   bool
		wantWords string
	}{
		{"a relay that refuses gift wraps", "restricted: no gift wraps here", 0, false,
			"the relay refused the alert (restricted)"},
		{"a mailbox that seals less than the alert", "", 64, false, "the monitor's mailbox wrapped no alert"},
		{"no relay to publish on", "", 0, true, "the relay took no connection"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			r := monitortest.NewRelay()
			if test.refusal != "" {
				r.Refusals[1059] = test.refusal
			}
			r.Serve(t)
			c := testkit.NewManualClock(start())
			relay := relayOf(r, c)
			if test.noRelay {
				relay.URL = "ws://[::1]:1/"
			}
			from, operator := mailboxes(c, test.maxSealed)
			notifier, err := monitor.NewGiftWrap(from, operator.PublicKey(), relay, 0)
			if err != nil {
				t.Fatal(err)
			}
			if got := wordsOf(notifier.Notify(context.Background(), roundsAlerts())); got != test.wantWords {
				t.Errorf("got %q, want %q", got, test.wantWords)
			}
			if kept := r.Events(); len(kept) != 0 {
				t.Errorf("the relay keeps %d events, want none", len(kept))
			}
		})
	}
}

func TestNewGiftWrapRefusesANotifierThatCantSend(t *testing.T) {
	c := testkit.NewManualClock(start())
	from, operator := mailboxes(c, 0)
	relay := monitor.Relay{URL: "wss://relay.example.org/", Signer: monitorKey(),
		Dial: ws.DialOptions{Options: ws.Options{MaxMessage: maxMessage}}}
	unsigned := relay
	unsigned.Signer = nil
	cleartext := relay
	cleartext.URL = "ws://relay.example.org/"
	tests := []struct {
		name    string
		mailbox contract.Mailbox
		to      string
		relay   monitor.Relay
		kind    nostr.Kind
	}{
		{"no mailbox", nil, operator.PublicKey(), relay, 0},
		{"a key in capitals", from, strings.ToUpper(operator.PublicKey()), relay, 0},
		{"a key cut short", from, operator.PublicKey()[:62], relay, 0},
		{"a relay with no signer to log in with", from, operator.PublicKey(), unsigned, 0},
		{"a relay over cleartext to a name", from, operator.PublicKey(), cleartext, 0},
		{"a kind out of range", from, operator.PublicKey(), relay, 65536},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			_, err := monitor.NewGiftWrap(test.mailbox, test.to, test.relay, test.kind)
			if !errors.Is(err, monitor.ErrOptions) {
				t.Errorf("got %v, want ErrOptions", err)
			}
		})
	}
}
