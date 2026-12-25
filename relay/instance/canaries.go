package instance

import (
	"strings"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// What the canaries are refused with, beyond the format's other refusals. Each says what the value must be, never
// what it was.
const (
	// NotStored is an accepted kind relays pass on and never store (NIP-01's ephemeral kinds), so no canary can
	// read its event back.
	NotStored strict.Problem = "not a kind relays store: outside 20000 to 29999, which they pass on and never store"
	// NotAddressable is a canary listing's kind that isn't addressable: each run's listing replaces the last at one
	// address, so the relay keeps one.
	NotAddressable strict.Problem = "not an addressable kind: 30000 to 39999"
	// BadTag is a tag that isn't a name, then its values.
	BadTag strict.Problem = "not a tag: a name, then its values"
	// OneChannel is alerts that name no channel, or two: they go by webhook or by gift wrap.
	OneChannel strict.Problem = "not one channel: alerts go by webhook or by gift wrap"
	// NotNPub is a key alerts go to that isn't written as NIP-19 writes a public key, "npub1" and its characters.
	NotNPub strict.Problem = "not a public key: NIP-19's npub"
	// NotRelayURL is a relay's URL that isn't wss:// and a host, with no user info, query or fragment.
	NotRelayURL strict.Problem = "not a relay's URL: wss:// and a host, with no user info, query or fragment"
)

// npubPrefix begins every public key NIP-19 writes.
const npubPrefix = "npub1"

// CanaryListing is the listing a search canary lists, so the search relay has a listing of the monitor's own to
// find: of an addressable kind the search relay indexes, in a category reserved for it, which the app never shows
// people.
type CanaryListing struct {
	// Kind is the listing's kind: an addressable kind, such as NIP-99's 30402.
	Kind int `json:"kind"`
	// Category is the reserved category, which the listing gives as its t tag.
	Category string `json:"category"`
	// Tags are the other tags the relay's write policy asks of a listing in the category, such as a location: each
	// a name, then its values. The canary sets its own tags beside them, as package monitor's Search says.
	Tags [][]string `json:"tags"`
}

// check checks a canary listing, which stands at path in the instance file.
func (l CanaryListing) check(c *checker, at string) {
	if nostr.Kind(l.Kind).Class() != nostr.Addressable {
		c.refuse(at+".kind", NotAddressable)
	}
	c.required(at+".category", l.Category)
	for index, tag := range l.Tags {
		if c.isFull() {
			break
		}
		if len(tag) == 0 || tag[0] == "" {
			c.refuse(at+".tags"+item(index), BadTag)
		}
	}
}

// Alerts is where the monitor tells an instance's operator of its canaries' changes of state: one channel, a webhook
// or a gift wrap.
type Alerts struct {
	// Webhook posts the alerts to a service the operator picks, which passes them on, as an email or a chat message;
	// or nil.
	Webhook *WebhookAlerts `json:"webhook"`
	// GiftWrap sends the alerts to the operator's key as private messages; or nil.
	GiftWrap *GiftWrapAlerts `json:"giftWrap"`
}

// WebhookAlerts is the webhook the monitor posts alerts to, named by the secrets that hold its URL and credential: a
// webhook's URL often holds the service's credential itself, so neither is ever written in the instance file.
type WebhookAlerts struct {
	// URL names the secret that holds the webhook's URL.
	URL config.Secret `json:"url"`
	// Authorization names the secret that holds the Authorization header the service asks for, or is zero when it
	// asks for none.
	Authorization config.Secret `json:"authorization"`
}

// GiftWrapAlerts is the key the monitor sends alerts to as private messages (NIP-17), each in a gift wrap (NIP-59)
// from the monitor's key, and the relay it publishes them on.
type GiftWrapAlerts struct {
	// To is the operator's public key, as NIP-19's npub, which the monitor checks as it starts.
	To string `json:"to"`
	// Relay is the wss:// URL of a relay the operator reads private messages on, which the monitor publishes the
	// alerts on, logging in with its key when the relay asks. An alert can't go through a relay that's down: one the
	// instance runs, or one behind its gate, carries no alert that it, or the gate, is down. Name a relay the
	// instance doesn't run for those, or send the alerts by webhook.
	Relay string `json:"relay"`
	// Kind is the kind of the messages, or zero for the monitor's own: NIP-17's private direct message.
	Kind int `json:"kind"`
}

// check checks alerts, which stand at path in the instance file: one channel, and the secrets it names among the
// instance's.
func (a Alerts) check(c *checker, at string, secrets config.Scope) {
	if (a.Webhook == nil) == (a.GiftWrap == nil) {
		c.refuse(at, OneChannel)
		return
	}
	if a.Webhook != nil {
		if a.Webhook.URL == (config.Secret{}) {
			c.refuse(at+".webhook.url", Missing)
		}
		c.knownSecret(at+".webhook.url", a.Webhook.URL, secrets)
		c.knownSecret(at+".webhook.authorization", a.Webhook.Authorization, secrets)
		return
	}
	if c.required(at+".giftWrap.to", a.GiftWrap.To) && !strings.HasPrefix(a.GiftWrap.To, npubPrefix) {
		c.refuse(at+".giftWrap.to", NotNPub)
	}
	if c.required(at+".giftWrap.relay", a.GiftWrap.Relay) && !isLink(a.GiftWrap.Relay, "wss") {
		c.refuse(at+".giftWrap.relay", NotRelayURL)
	}
	c.kind(at+".giftWrap.kind", a.GiftWrap.Kind)
}

// knownSecret refuses, with config.UnknownSecret, a secret given at path that the instance's secrets don't name; a
// secret not given is no refusal of its.
func (c *checker) knownSecret(at string, secret config.Secret, secrets config.Scope) {
	if secret == (config.Secret{}) {
		return
	}
	if _, err := secrets.SecretPath(secret); err != nil {
		c.refuse(at, config.UnknownSecret)
	}
}
