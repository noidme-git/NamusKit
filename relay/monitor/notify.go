package monitor

import (
	"bytes"
	"cmp"
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/url"
	"strconv"
	"strings"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// maxWebhookAnswer is how much of a webhook service's answer a Webhook reads, so its connection can carry the next
// post, before it lets the rest go.
const maxWebhookAnswer = 64 << 10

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

// Webhook is a Notifier that posts each round's alerts to a URL, for a service the operator picks to pass on: as an
// email, a chat message or a page. It posts one JSON object: "text", the alerts as lines for a person to read
// (Alert.String), which a chat service's incoming webhook shows as it is; and "alerts", the alerts as values. Make
// one with NewWebhook.
type Webhook struct {
	url    string
	header http.Header
	client *http.Client
}

// NewWebhook makes a Webhook that posts to webhookURL, an https:// URL, or http:// to a loopback address written as
// one, with header's headers, such as a credential the service asks for, and its own Content-Type. The URL and the
// headers may hold the service's credential, so no error a Webhook returns holds either. transport carries its
// posts, nil meaning http.DefaultTransport; it follows no redirect. It returns ErrOptions for a URL NIP11 doesn't
// take.
func NewWebhook(webhookURL string, header http.Header, transport http.RoundTripper) (*Webhook, error) {
	if checkHTTPURL(webhookURL) != nil {
		return nil, ErrOptions
	}
	return &Webhook{url: webhookURL, header: header.Clone(), client: httpClient(transport)}, nil
}

// Notify posts alerts within ctx, and returns nil once the service answers with a 2xx status. It fails in fixed
// words, as a canary does, over the error that made it fail with the URL taken out.
func (w *Webhook) Notify(ctx context.Context, alerts []Alert) error {
	body, err := json.Marshal(struct {
		Text   string  `json:"text"`
		Alerts []Alert `json:"alerts"`
	}{text(alerts), alerts})
	if err != nil {
		return failed("the alerts make no JSON", err)
	}
	request, err := http.NewRequestWithContext(ctx, http.MethodPost, w.url, bytes.NewReader(body))
	if err != nil {
		return failed("the webhook didn't answer", withoutURL(err))
	}
	if w.header != nil {
		request.Header = w.header.Clone()
	}
	request.Header.Set("Content-Type", "application/json")
	response, err := w.client.Do(request)
	if err != nil {
		return failed("the webhook didn't answer", withoutURL(err))
	}
	defer response.Body.Close()
	_, _ = io.Copy(io.Discard, io.LimitReader(response.Body, maxWebhookAnswer))
	if response.StatusCode < 200 || response.StatusCode > 299 {
		return failed("the webhook answered "+strconv.Itoa(response.StatusCode), nil)
	}
	return nil
}

// withoutURL is err without the URL a *url.Error adds to it, which may hold a webhook's credential.
func withoutURL(err error) error {
	var withURL *url.Error
	if errors.As(err, &withURL) {
		return withURL.Err
	}
	return err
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
