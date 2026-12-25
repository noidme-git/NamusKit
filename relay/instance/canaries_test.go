package instance_test

import (
	"testing"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/seal"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// monitoredSecrets begins the secrets of the tests' monitored instance: those its canaries may name, then the minimal
// instance's.
const monitoredSecrets = `"secrets":{"monitor-key":"/etc/relay/secrets/monitor.key",` +
	`"alerts-webhook":"/etc/relay/secrets/alerts-webhook","alerts-token":"/etc/relay/secrets/alerts-token",`

// monitored is the minimal instance with canaries, written as an instance file writes them, and the secrets they may
// name.
func monitored(t *testing.T, canaries string) string {
	t.Helper()
	return edited(t, `"secrets":{`, `"canaries":`+canaries+`,`+monitoredSecrets)
}

func TestTheCanariesNameTheMonitorsKeyAndWhereItsAlertsGo(t *testing.T) {
	operator, err := seal.EncodeNPub(nostrtest.NewSigner("operator").PublicKey())
	if err != nil {
		t.Fatal(err)
	}
	giftWrap := func(fields string) string { return `{"every":"5m","alerts":{"giftWrap":{` + fields + `}}}` }
	webhook := func(fields string) string { return `{"every":"5m","alerts":{"webhook":{` + fields + `}}}` }
	at := func(path string, problem strict.Problem) strict.Errors {
		return strict.Errors{{Path: path, Problem: problem}}
	}
	tests := []struct {
		name     string
		canaries string
		want     strict.Errors
	}{
		{"the monitor's key", `{"every":"5m","key":"#secret:monitor-key"}`, nil},
		{"alerts by webhook", webhook(`"url":"#secret:alerts-webhook"`), nil},
		{"alerts by webhook, with the credential its service asks for",
			webhook(`"url":"#secret:alerts-webhook","authorization":"#secret:alerts-token"`), nil},
		{"alerts by gift wrap", giftWrap(`"to":"` + operator + `"`), nil},
		{"alerts by gift wrap, in messages of a kind the operator's app reads",
			giftWrap(`"to":"` + operator + `","kind":1`), nil},
		{"a key the instance doesn't name", `{"every":"5m","key":"#secret:monitor"}`,
			at("$.canaries.key", config.UnknownSecret)},
		{"a key written in its secret's place", `{"every":"5m","key":"/etc/relay/secrets/monitor.key"}`,
			at("$.canaries.key", config.BadSecret)},
		{"alerts on no channel", `{"every":"5m","alerts":{}}`, at("$.canaries.alerts", instance.OneChannel)},
		{"alerts on two channels",
			`{"every":"5m","alerts":{"webhook":{"url":"#secret:alerts-webhook"},"giftWrap":{"to":"` + operator + `"}}}`,
			at("$.canaries.alerts", instance.OneChannel)},
		{"a webhook with no URL", webhook(``), at("$.canaries.alerts.webhook.url", instance.Missing)},
		{"a webhook's URL the instance doesn't name", webhook(`"url":"#secret:hook"`),
			at("$.canaries.alerts.webhook.url", config.UnknownSecret)},
		{"a webhook's URL written in its secret's place", webhook(`"url":"https://hooks.example.org/alerts"`),
			at("$.canaries.alerts.webhook.url", config.BadSecret)},
		{"a webhook's credential the instance doesn't name",
			webhook(`"url":"#secret:alerts-webhook","authorization":"#secret:token"`),
			at("$.canaries.alerts.webhook.authorization", config.UnknownSecret)},
		{"a webhook's credential written in its secret's place",
			webhook(`"url":"#secret:alerts-webhook","authorization":"Bearer abcdefghijklmnopqrstuvwxyz"`),
			at("$.canaries.alerts.webhook.authorization", config.InlineKey)},
		{"a gift wrap to no key", giftWrap(``), at("$.canaries.alerts.giftWrap.to", instance.Missing)},
		{"a gift wrap to a key that isn't an npub", giftWrap(`"to":"operator@example.org"`),
			at("$.canaries.alerts.giftWrap.to", instance.NotNPub)},
		{"a gift wrap to a secret key", giftWrap(`"to":"nsec1qqqqqqqqqqqqqq"`),
			at("$.canaries.alerts.giftWrap.to", config.InlineKey)},
		{"a gift wrap of a kind out of range", giftWrap(`"to":"` + operator + `","kind":70000`),
			at("$.canaries.alerts.giftWrap.kind", instance.BadKind)},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			_, err := instance.Parse([]byte(monitored(t, test.canaries)))
			checkRefusals(t, err, test.want)
		})
	}
}

func TestTheCanariesKeyAndAlertsAreReadAsTheyAreWritten(t *testing.T) {
	operator, err := seal.EncodeNPub(nostrtest.NewSigner("operator").PublicKey())
	if err != nil {
		t.Fatal(err)
	}
	read := func(canaries string) instance.Canaries {
		t.Helper()
		got, err := instance.Parse([]byte(monitored(t, canaries)))
		if err != nil || got.Canaries == nil {
			t.Fatalf("refused: %v", err)
		}
		return *got.Canaries
	}
	secret := func(text string) config.Secret {
		var s config.Secret
		if err := s.UnmarshalText([]byte(text)); err != nil {
			t.Fatal(err)
		}
		return s
	}

	byWebhook := read(`{"every":"5m","key":"#secret:monitor-key","alerts":{"webhook":` +
		`{"url":"#secret:alerts-webhook","authorization":"#secret:alerts-token"}}}`)
	if byWebhook.Key != secret("#secret:monitor-key") || byWebhook.Alerts == nil || byWebhook.Alerts.GiftWrap != nil ||
		*byWebhook.Alerts.Webhook != (instance.WebhookAlerts{URL: secret("#secret:alerts-webhook"),
			Authorization: secret("#secret:alerts-token")}) {
		t.Errorf("read %+v", byWebhook)
	}
	byGiftWrap := read(`{"every":"5m","alerts":{"giftWrap":{"to":"` + operator + `","kind":1}}}`)
	if byGiftWrap.Key != (config.Secret{}) || byGiftWrap.Alerts == nil || byGiftWrap.Alerts.Webhook != nil ||
		*byGiftWrap.Alerts.GiftWrap != (instance.GiftWrapAlerts{To: operator, Kind: 1}) {
		t.Errorf("read %+v", byGiftWrap)
	}
}
