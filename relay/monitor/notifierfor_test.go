package monitor_test

import (
	"context"
	"errors"
	"io"
	"io/fs"
	"net/http"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/contract/contracttest"
	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/monitor"
	"github.com/noidme-git/NamusKit/relay/monitor/monitortest"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/seal"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/webhook"
	"github.com/noidme-git/NamusKit/relay/wrap"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// secretOf is a secret's name, as an instance file writes it.
func secretOf(t *testing.T, text string) config.Secret {
	t.Helper()
	var secret config.Secret
	if err := secret.UnmarshalText([]byte(text)); err != nil {
		t.Fatal(err)
	}
	return secret
}

// secretsOf reads the values of the secrets values gives, by their names as an instance file writes them, as a
// command reads the files that hold them: each with its last newline. It reads no other.
func secretsOf(t *testing.T, values map[string]string) func(config.Secret) ([]byte, error) {
	return func(secret config.Secret) ([]byte, error) {
		for name, value := range values {
			if secret == secretOf(t, name) {
				return []byte(value + "\n"), nil
			}
		}
		return nil, fs.ErrNotExist
	}
}

// webhookPost is what the tests' webhook service was sent.
type webhookPost struct {
	host, path, authorization string
	body                      string
}

// alertedInstance is sampleInstance with its alerts going by alerts, and its modules served over TLS as
// serveSample serves them, with a webhook service at hooks.example.org beside them; it gives the setup that reaches
// them all, and each post the service takes.
func alertedInstance(t *testing.T, alerts instance.Alerts) (instance.Instance, monitor.Setup, *sampleModules,
	<-chan webhookPost) {
	t.Helper()
	inst := sampleInstance()
	inst.Canaries.Alerts = &alerts
	c := testkit.NewManualClock(start())
	m, setup := serveSample(t, c)
	posts := make(chan webhookPost, 4)
	modules := setup.Transport
	hooks, _ := monitortest.ServeTLS(t, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		body, _ := io.ReadAll(r.Body)
		posts <- webhookPost{host: r.Host, path: r.URL.Path, authorization: r.Header.Get("Authorization"),
			body: string(body)}
	}))
	hooksTransport := hooks.Transport()
	t.Cleanup(hooksTransport.CloseIdleConnections)
	setup.Transport = roundTripper(func(r *http.Request) (*http.Response, error) {
		if r.URL.Host == "hooks.example.org" {
			return hooksTransport.RoundTrip(r)
		}
		return modules.RoundTrip(r)
	})
	setup.Mailbox = contracttest.NewMailbox("monitor", nil, c.Now, wrap.Options{})
	return inst, setup, m, posts
}

// roundTripper is a function as an HTTP transport.
type roundTripper func(*http.Request) (*http.Response, error)

// RoundTrip calls the function.
func (f roundTripper) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

// operatorNPub is the operator's key, which the tests' alerts go to by gift wrap, as NIP-19 writes it.
func operatorNPub(t *testing.T, operator *contracttest.Mailbox) string {
	t.Helper()
	npub, err := seal.EncodeNPub(operator.PublicKey())
	if err != nil {
		t.Fatal(err)
	}
	return npub
}

func TestAnInstancesAlertsGoByWebhookToTheURLItsSecretHolds(t *testing.T) {
	tests := []struct {
		name              string
		authorization     string
		wantAuthorization string
	}{
		{"a service that asks for no credential", "", ""},
		{"a service that asks for one", "#secret:alerts-token", "Bearer a-test-token"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			alerts := instance.Alerts{Webhook: &config.Webhook{URL: secretOf(t, "#secret:alerts-webhook")}}
			if test.authorization != "" {
				alerts.Webhook.Authorization = secretOf(t, test.authorization)
			}
			inst, setup, _, posts := alertedInstance(t, alerts)
			setup.Secret = secretsOf(t, map[string]string{
				"#secret:alerts-webhook": "https://hooks.example.org/alerts",
				"#secret:alerts-token":   "Bearer a-test-token",
			})
			notifier, err := monitor.NotifierFor(inst, setup)
			if err != nil {
				t.Fatal(err)
			}
			if err := notifier.Notify(context.Background(), roundsAlerts()); err != nil {
				t.Fatalf("Notify: %v", err)
			}
			select {
			case post := <-posts:
				if post.host != "hooks.example.org" || post.path != "/alerts" ||
					post.authorization != test.wantAuthorization || !strings.Contains(post.body, `"canary":"relay.nip11"`) {
					t.Errorf("posted %+v: want the round's alerts at the secret's URL, with Authorization %q", post,
						test.wantAuthorization)
				}
			default:
				t.Fatal("the webhook was posted nothing")
			}
		})
	}
}

// An alert by gift wrap goes on the relay the instance names, which the operator reads private messages on: never on
// the instance's own relay, so it goes while that relay is down, the failure an operator most needs to hear of.
func TestAnInstancesAlertsGoByGiftWrapToTheOperatorsKeyOnTheRelayItNames(t *testing.T) {
	tests := []struct {
		name       string
		kind       int
		originDown bool
		wantKind   nostr.Kind
	}{
		{"in the monitor's own kind of message", 0, false, monitor.DefaultAlertKind},
		{"in a kind the operator's app reads", 1, false, 1},
		{"while the instance's relay is down", 0, true, monitor.DefaultAlertKind},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			operator := contracttest.NewMailbox("operator", nil, start, wrap.Options{})
			inst, setup, m, _ := alertedInstance(t, instance.Alerts{GiftWrap: &instance.GiftWrapAlerts{
				To: operatorNPub(t, operator), Relay: "wss://messages.example.org/", Kind: test.kind}})
			m.originDown.Store(test.originDown)
			notifier, err := monitor.NotifierFor(inst, setup)
			if err != nil {
				t.Fatal(err)
			}
			if err := notifier.Notify(context.Background(), roundsAlerts()); err != nil {
				t.Fatalf("Notify: %v", err)
			}
			if kept := m.relay.Events(); len(kept) != 0 {
				t.Errorf("the instance's relay keeps %d events, want no alert", len(kept))
			}
			kept := m.messages.Events()
			if len(kept) != 1 || kept[0].Kind != 1059 ||
				!slices.Equal(kept[0].TagValues("p"), []string{operator.PublicKey()}) {
				t.Fatalf("the operator's relay keeps %+v, want one gift wrap to the operator's key", kept)
			}
			opened, err := operator.Unwrap(context.Background(), kept[0])
			if err != nil {
				t.Fatalf("the operator can't open the wrap: %v", err)
			}
			if opened.Seal.PubKey != setup.Mailbox.PublicKey() || opened.Rumor.Kind != test.wantKind ||
				opened.Rumor.Content != roundsText {
				t.Errorf("the operator read %+v sealed by %s, want the alerts' text from the monitor's key, of kind %d",
					opened.Rumor, opened.Seal.PubKey, test.wantKind)
			}
			if logins := m.messages.LoggedIn(); len(logins) != 1 ||
				!slices.Equal(logins[0].TagValues("relay"), []string{"wss://messages.example.org/"}) {
				t.Errorf("the operator's relay took logins %+v, want one at its own URL", logins)
			}
		})
	}
}

func TestNotifierForRefusesAlertsItCantSend(t *testing.T) {
	operator := contracttest.NewMailbox("operator", nil, start, wrap.Options{})
	webhookTo := func(t *testing.T, url, authorization string) (*instance.Alerts, func(config.Secret) ([]byte, error)) {
		alerts := &instance.Alerts{Webhook: &config.Webhook{URL: secretOf(t, "#secret:alerts-webhook"),
			Authorization: secretOf(t, "#secret:alerts-token")}}
		return alerts, secretsOf(t, map[string]string{"#secret:alerts-webhook": url,
			"#secret:alerts-token": authorization})
	}
	tests := []struct {
		name      string
		edit      func(t *testing.T, inst *instance.Instance, setup *monitor.Setup)
		wantWords string
	}{
		{"an instance nothing monitors", func(_ *testing.T, inst *instance.Instance, _ *monitor.Setup) {
			inst.Canaries = nil
		}, "the instance names no canaries"},
		{"canaries that name no alerts", func(_ *testing.T, inst *instance.Instance, _ *monitor.Setup) {
			inst.Canaries.Alerts = nil
		}, "the instance's canaries don't name one channel for their alerts"},
		{"a webhook and no way to read its secrets", func(t *testing.T, inst *instance.Instance, setup *monitor.Setup) {
			inst.Canaries.Alerts, _ = webhookTo(t, "https://hooks.example.org/alerts", "Bearer a-test-token")
			setup.Secret = nil
		}, "the instance's alerts go by webhook, and the setup gives no way to read its secrets"},
		{"a webhook's URL that can't be read", func(t *testing.T, inst *instance.Instance, setup *monitor.Setup) {
			inst.Canaries.Alerts, _ = webhookTo(t, "https://hooks.example.org/alerts", "Bearer a-test-token")
			setup.Secret = secretsOf(t, nil)
		}, "webhook: its URL's secret can't be read: file does not exist"},
		{"a webhook's URL over cleartext", func(t *testing.T, inst *instance.Instance, setup *monitor.Setup) {
			inst.Canaries.Alerts, setup.Secret = webhookTo(t, "http://hooks.example.org/alerts?token=hidden-word",
				"Bearer a-test-token")
		}, string(webhook.ErrURL)},
		{"a webhook's credential of two lines", func(t *testing.T, inst *instance.Instance, setup *monitor.Setup) {
			inst.Canaries.Alerts, setup.Secret = webhookTo(t, "https://hooks.example.org/alerts",
				"Bearer hidden-word\nX-Other: hidden-word")
		}, "webhook: a secret that isn't one line of text (its Authorization header)"},
		{"a gift wrap and no mailbox", func(_ *testing.T, _ *instance.Instance, setup *monitor.Setup) {
			setup.Mailbox = nil
		}, "the instance's alerts go by gift wrap, and the setup gives no mailbox to wrap them"},
		{"a gift wrap to a key that isn't one", func(t *testing.T, inst *instance.Instance, _ *monitor.Setup) {
			npub, last := operatorNPub(t, operator), "q"
			if strings.HasSuffix(npub, last) {
				last = "p"
			}
			inst.Canaries.Alerts.GiftWrap.To = npub[:len(npub)-1] + last
		}, "the instance's alerts go to a key that isn't an npub"},
		{"a gift wrap on no relay", func(_ *testing.T, inst *instance.Instance, _ *monitor.Setup) {
			inst.Canaries.Alerts.GiftWrap.Relay = ""
		}, "the instance's gift wrap names no relay the monitor can publish on: wss://, or ws:// to a loopback address"},
		{"a gift wrap on a relay over cleartext", func(_ *testing.T, inst *instance.Instance, _ *monitor.Setup) {
			inst.Canaries.Alerts.GiftWrap.Relay = "ws://messages.example.org/"
		}, "the instance's gift wrap names no relay the monitor can publish on: wss://, or ws:// to a loopback address"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			inst := sampleInstance()
			inst.Canaries.Alerts = &instance.Alerts{GiftWrap: &instance.GiftWrapAlerts{To: operatorNPub(t, operator),
				Relay: "wss://messages.example.org/"}}
			setup := sampleSetup(newClock(), ws.DialOptions{}, nil)
			setup.Mailbox = contracttest.NewMailbox("monitor", nil, start, wrap.Options{})
			test.edit(t, &inst, &setup)
			_, err := monitor.NotifierFor(inst, setup)
			if !errors.Is(err, monitor.ErrOptions) || !strings.HasSuffix(wordsOf(err), ": "+test.wantWords) {
				t.Errorf("got %v, want ErrOptions: %s", err, test.wantWords)
			}
			if strings.Contains(wordsOf(err), "hidden-word") {
				t.Errorf("the refusal holds a secret's value: %v", err)
			}
		})
	}
}
