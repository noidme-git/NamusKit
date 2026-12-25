package monitor

import (
	"cmp"
	"context"
	"encoding/json"
	"strings"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/webhook"
)

// DefaultAlertKind is the kind of the messages a GiftWrap sends when it isn't given one: NIP-17's private direct
// message, which a messenger shows in a conversation with the key it comes from.
const DefaultAlertKind nostr.Kind = 14

// text is alerts as lines for a person to read (Alert.String), one an alert, in their order.
func text(alerts []Alert) string {
	lines := make([]string, len(alerts))
	for index, alert := range alerts {
		lines[index] = alert.String()
	}
	return strings.Join(lines, "\n")
}

// Webhook is a Notifier that posts each round's alerts through a webhook (package webhook), for a service the
// operator picks to pass on: as an email, a chat message or a page. It posts one JSON object: "text", the alerts as
// lines for a person to read (Alert.String), which a chat service's incoming webhook shows as it is; and "alerts", the
// alerts as values. Make one with NewWebhook.
type Webhook struct {
	hook *webhook.Webhook
}

// NewWebhook makes a Webhook that posts through hook, which says where, with what credential and over what
// transport. It returns ErrOptions for no hook.
func NewWebhook(hook *webhook.Webhook) (*Webhook, error) {
	if hook == nil {
		return nil, ErrOptions
	}
	return &Webhook{hook: hook}, nil
}

// Notify posts alerts within ctx, and returns nil once the service answers with a 2xx status. It fails with the
// webhook's error, in fixed words that hold neither the URL nor a credential (package webhook).
func (w *Webhook) Notify(ctx context.Context, alerts []Alert) error {
	body, err := json.Marshal(struct {
		Text   string  `json:"text"`
		Alerts []Alert `json:"alerts"`
	}{text(alerts), alerts})
	if err != nil {
		return failed("the alerts make no JSON", err)
	}
	return w.hook.Post(ctx, body)
}

// GiftWrap is a Notifier that sends each round's alerts to a key as a private message (NIP-17): a rumor from the
// mailbox's key, which names the recipient in its one p tag and holds the alerts as lines for a person to read
// (Alert.String), wrapped to the recipient by the mailbox (NIP-59) and published on a relay, which must take it. The
// operator reads the alerts as messages from the monitor's key, which stays wherever the mailbox keeps it, such as
// the operator's own machine. Make one with NewGiftWrap.
type GiftWrap struct {
	mailbox contract.Mailbox
	to      string
	relay   Relay
	kind    nostr.Kind
}

// NewGiftWrap makes a GiftWrap that sends alerts from mailbox to the key to, as 64 lowercase hex digits, in messages
// of kind, zero meaning DefaultAlertKind, published on relay. relay's Signer logs in when the relay asks, so a relay
// that asks learns the wrap comes from that key: publish on the operator's own relay. It returns ErrOptions for no
// mailbox, a key that isn't 64 lowercase hex digits, a kind out of range, or a Relay Accepted doesn't take.
func NewGiftWrap(mailbox contract.Mailbox, to string, relay Relay, kind nostr.Kind) (*GiftWrap, error) {
	if mailbox == nil || (contract.Ref{Type: contract.RefKey, Value: to}).Validate() != nil || !kind.IsValid() ||
		relay.check() != nil {
		return nil, ErrOptions
	}
	return &GiftWrap{mailbox: mailbox, to: to, relay: relay, kind: cmp.Or(kind, DefaultAlertKind)}, nil
}

// Notify wraps alerts in one message to the recipient, dated now on relay's clock, and publishes the wrap on relay,
// on a connection of its own, within ctx. It fails when the mailbox wraps no message, such as one longer than it
// seals, or when the relay doesn't take the wrap.
func (g *GiftWrap) Notify(ctx context.Context, alerts []Alert) error {
	rumor := nostr.Event{Kind: g.kind, CreatedAt: g.relay.clock().Now().Unix(), Tags: [][]string{{"p", g.to}},
		Content: text(alerts)}
	wrapped, err := g.mailbox.Wrap(ctx, rumor, g.to)
	if err != nil {
		return failed("the monitor's mailbox wrapped no alert", err)
	}
	return publish(ctx, g.relay, wrapped, "the relay refused the alert")
}
