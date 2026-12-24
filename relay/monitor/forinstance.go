package monitor

import (
	"fmt"
	"net/http"
	"net/url"
	"path"
	"time"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/pushclient"
	"github.com/noidme-git/NamusKit/relay/pushenv"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// Setup is what an instance's canaries need beside its file: the monitor's key, how they connect, and what the
// instance's profiles and the operator's lists give.
type Setup struct {
	// Signer signs the canaries' events and logins: the monitor's own key.
	Signer nostr.Signer
	// Dial is how each socket opens, as a Relay's Dial says: MaxMessage, which it must give; the clock the canaries
	// date their events and wait by, the push relay's canaries too, nil meaning the system's; and the TLS and the
	// dialer of each wss:// URL.
	Dial ws.DialOptions
	// Transport carries the canaries' HTTP requests, to the relay's document, the blob server and the push relay;
	// nil means http.DefaultTransport.
	Transport http.RoundTripper
	// Lifetime is how long a canary event or listing lives; zero means DefaultLifetime.
	Lifetime time.Duration
	// Refusal is the reason the relay's policy profile gives the instance's refused kind, which the relay's refused
	// canary expects: required when the instance's canaries name a refused kind.
	Refusal nostr.Reason
	// Blob is the SHA-256, as 64 lowercase hex digits, of a blob the blob server keeps for its canary to ask for:
	// required when people reach a blob server of the instance. An instance file names no hash, so it comes from the
	// operator's list.
	Blob string
	// Push holds the push relay's key and labels for each app it serves, by the app's name, from the apps' push
	// profiles: required for each app of a push relay people reach.
	Push map[string]PushApp
}

// PushApp is what a push relay's canary seals its hello with for one app the push relay serves.
type PushApp struct {
	// Key is the push relay's key the app's requests are sealed to.
	Key pushenv.ServerKey
	// Labels are the labels the app's push profile binds its requests and answers to.
	Labels pushenv.Labels
}

// ForInstance makes the canaries of inst: the relay's, and one for each other module it runs that people reach, each
// at the URL its route gives, wss:// for a socket and https:// for HTTP, in the order inst lists its modules:
//   - the relay: "relay.nip11", which expects the name inst gives the relay's document, when it gives one;
//     "relay.accepted", when inst's canaries name an accepted kind; and "relay.refused", when they name a refused
//     kind, which expects setup's Refusal. The relay is reached at its own route, or else at the gate's, in front of
//     it;
//   - the gate: "gate.login";
//   - search: "search.listing", for inst's canary listing, listed on the relay and searched for on search;
//   - the blob server: "blob.head", for setup's Blob;
//   - the push relay: "push.hello.<app>" for each app it serves, sealed with setup's key and labels for the app,
//     through a client that tries once, so each round sees one try.
//
// The policy has no canary of its own: the relay's refused kind checks it. Moderation listens nowhere, and has none.
// A module with no route, which nothing outside its host reaches, has none either: the monitor reaches modules as
// people do. It returns ErrOptions, with words that say why, for an inst whose canaries are nil, a setup with no
// signer or no message limit, or a canary inst asks for that setup can't make: a refused kind with no Refusal,
// kinds for a relay no route reaches, search with no canary listing or no relay to list it on, a blob server with
// no Blob, or a push app with no PushApp.
func ForInstance(inst instance.Instance, setup Setup) ([]Canary, error) {
	switch {
	case inst.Canaries == nil:
		return nil, refuse("the instance names no canaries")
	case setup.Signer == nil || setup.Dial.MaxMessage <= 0:
		return nil, refuse("the setup gives no signer or no message limit")
	}
	made := canaryMaker{inst: inst, setup: setup, relay: relayRoute(inst)}
	var canaries []Canary
	for _, module := range inst.Modules {
		more, err := made.of(module)
		if err != nil {
			return nil, err
		}
		canaries = append(canaries, more...)
	}
	return canaries, nil
}

// canaryMaker makes an instance's canaries, module by module.
type canaryMaker struct {
	inst  instance.Instance
	setup Setup
	relay *instance.Route // the route that reaches the relay; nil when none does
}

// of makes the canaries of one module of the instance.
func (m canaryMaker) of(module instance.Module) ([]Canary, error) {
	if module.Module == instance.Relay {
		return m.ofRelay(module)
	}
	if module.Route == nil {
		return nil, nil
	}
	switch module.Module {
	case instance.Gate:
		return one(Login("gate.login", m.socket(module.Route)))
	case instance.Search:
		return m.ofSearch(module.Route)
	case instance.Blob:
		if (contract.Ref{Type: contract.RefBlob, Value: m.setup.Blob}).Validate() != nil {
			return nil, refuse("the blob server runs, and the setup names no blob, by its SHA-256, for it to ask for")
		}
		return one(Head("blob.head", address("https", module.Route, m.setup.Blob), m.setup.Transport))
	case instance.Push:
		return m.ofPush(module)
	}
	return nil, nil
}

// ofRelay makes the relay's canaries: its document's, and those of the kinds the instance's canaries name.
func (m canaryMaker) ofRelay(module instance.Module) ([]Canary, error) {
	kinds := m.inst.Canaries
	switch {
	case m.relay == nil && (kinds.Accepted != nil || kinds.Refused != nil):
		return nil, refuse("the instance's canaries name kinds for a relay no route reaches")
	case m.relay == nil:
		return nil, nil
	case kinds.Refused != nil && m.setup.Refusal.Code == "":
		return nil, refuse("the instance's canaries name a refused kind, and the setup gives no refusal to expect")
	}
	var name string
	if module.NIP11 != nil {
		name = module.NIP11.Name
	}
	document, err := NIP11("relay.nip11", address("https", m.relay, ""), name, m.setup.Transport)
	if err != nil {
		return nil, err
	}
	canaries := []Canary{document}
	if kinds.Accepted != nil {
		accepted, err := Accepted("relay.accepted", m.socket(m.relay), nostr.Kind(*kinds.Accepted))
		if err != nil {
			return nil, err
		}
		canaries = append(canaries, accepted)
	}
	if kinds.Refused != nil {
		refused, err := Refused("relay.refused", m.socket(m.relay), nostr.Kind(*kinds.Refused), m.setup.Refusal)
		if err != nil {
			return nil, err
		}
		canaries = append(canaries, refused)
	}
	return canaries, nil
}

// ofSearch makes search's canary, which lists the instance's canary listing on the relay and looks for it on search
// at route.
func (m canaryMaker) ofSearch(route *instance.Route) ([]Canary, error) {
	listing := m.inst.Canaries.Listing
	switch {
	case listing == nil:
		return nil, refuse("search runs, and the instance's canaries name no listing for it")
	case m.relay == nil:
		return nil, refuse("search runs, and no route reaches the relay to list its canary on")
	}
	return one(Search("search.listing", m.socket(m.relay), m.socket(route),
		Listing{Kind: nostr.Kind(listing.Kind), Category: listing.Category, Tags: listing.Tags}))
}

// ofPush makes the push relay's canaries, one for each app it serves.
func (m canaryMaker) ofPush(module instance.Module) ([]Canary, error) {
	canaries := make([]Canary, 0, len(module.Apps))
	for _, app := range module.Apps {
		keys, ok := m.setup.Push[app.Name]
		if !ok {
			return nil, refuse("the push relay serves an app the setup gives no key and labels for")
		}
		client, err := pushclient.New(pushclient.Options{URL: address("https", module.Route, ""), Key: keys.Key,
			Labels: keys.Labels, Tries: 1, Clock: m.setup.Dial.Clock, Transport: m.setup.Transport})
		if err != nil {
			return nil, err
		}
		hello, err := Hello("push.hello."+app.Name, client)
		if err != nil {
			return nil, err
		}
		canaries = append(canaries, hello)
	}
	return canaries, nil
}

// socket is how canaries reach the socket at route.
func (m canaryMaker) socket(route *instance.Route) Relay {
	return Relay{URL: address("wss", route, ""), Dial: m.setup.Dial, Signer: m.setup.Signer,
		Lifetime: m.setup.Lifetime}
}

// relayRoute is the route that reaches inst's relay: its own, or else the gate's in front of it; nil when neither
// has one.
func relayRoute(inst instance.Instance) *instance.Route {
	var gate *instance.Route
	for _, module := range inst.Modules {
		switch {
		case module.Module == instance.Relay && module.Route != nil:
			return module.Route
		case module.Module == instance.Gate:
			gate = module.Route
		}
	}
	return gate
}

// address is the URL of scheme at route's hostname, at route's path with name after it when name isn't empty.
func address(scheme string, route *instance.Route, name string) string {
	return (&url.URL{Scheme: scheme, Host: route.Hostname, Path: path.Join(route.Path, name)}).String()
}

// one is a canary and its constructor's error, as a list of canaries.
func one(canary Canary, err error) ([]Canary, error) {
	if err != nil {
		return nil, err
	}
	return []Canary{canary}, nil
}

// refuse is ErrOptions, with words that say which canary ForInstance can't make, or why it makes none.
func refuse(words string) error {
	return fmt.Errorf("%w: %s", ErrOptions, words)
}
