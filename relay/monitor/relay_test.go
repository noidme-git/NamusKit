package monitor_test

import (
	"errors"
	"slices"
	"strconv"
	"testing"

	"github.com/noidme-git/NamusKit/relay/monitor"
	"github.com/noidme-git/NamusKit/relay/monitor/monitortest"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// The kinds the tests' relays accept and refuse, and the refusal their profile gives the refused one.
const (
	acceptedKind nostr.Kind = 1059
	refusedKind  nostr.Kind = 4
)

// refusal is the reason the tests' profile gives the refused kind.
func refusal() nostr.Reason {
	return nostr.Reason{Code: nostr.CodeBlocked, Words: "not on this relay", Rule: "kinds"}
}

// relayCanaries are the relay's three canaries, for a relay whose document names wantName.
func relayCanaries(t *testing.T, r *monitortest.Relay, c monitor.Clock, wantName string) []monitor.Canary {
	t.Helper()
	nip11, err := monitor.NIP11("relay.nip11", r.DocumentURL, wantName, nil)
	if err != nil {
		t.Fatalf("NIP11: %v", err)
	}
	accepted, err := monitor.Accepted("relay.accepted", relayOf(r, c), acceptedKind)
	if err != nil {
		t.Fatalf("Accepted: %v", err)
	}
	refused, err := monitor.Refused("relay.refused", relayOf(r, c), refusedKind, refusal())
	if err != nil {
		t.Fatalf("Refused: %v", err)
	}
	return []monitor.Canary{nip11, accepted, refused}
}

func TestTheRelaysCanariesPassAgainstARelayThatDoesItsJob(t *testing.T) {
	tests := []struct {
		name      string
		challenge string
	}{
		{"a relay that asks for no login", ""},
		{"a relay, or a gate in front of it, that asks for a login first", "a challenge"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			r := monitortest.NewRelay()
			r.Challenge = test.challenge
			r.Refusals[refusedKind] = refusal().String()
			r.Serve(t)
			c := newClock()
			for _, canary := range relayCanaries(t, r, c, "Test relay") {
				if err := checked(canary); err != nil {
					t.Errorf("%s: %v", canary.Name, err)
				}
			}

			kept := r.Events()
			if len(kept) != 1 {
				t.Fatalf("the relay keeps %d events, want the accepted canary's alone", len(kept))
			}
			canary := kept[0]
			me := monitorKey().PublicKey()
			expires := strconv.FormatInt(start().Add(monitor.DefaultLifetime).Unix(), 10)
			if canary.Kind != acceptedKind || canary.PubKey != me || canary.CreatedAt != start().Unix() ||
				!slices.Equal(canary.TagValues("p"), []string{me}) ||
				!slices.Equal(canary.TagValues("expiration"), []string{expires}) {
				t.Errorf("the canary event is %+v: want kind %d from the monitor's key, dated now, naming its key in "+
					"its p tag and expiring %v later", canary, acceptedKind, monitor.DefaultLifetime)
			}
			if logins := r.LoggedIn(); test.challenge != "" && len(logins) == 0 {
				t.Error("the canaries never logged in")
			}
		})
	}
}

func TestARelayCanaryFailsWhenTheRelayFailsAtItsJob(t *testing.T) {
	tests := []struct {
		name      string
		set       func(r *monitortest.Relay)
		wantName  string
		canary    int // 0: NIP-11, 1: accepted, 2: refused
		wantWords string
	}{
		{"a document that names another relay", func(*monitortest.Relay) {}, "Another relay", 0,
			"the relay's document names another relay"},
		{"a document that doesn't answer", func(r *monitortest.Relay) { r.DocumentStatus = 502 }, "", 0,
			"the relay's document answered 502"},
		{"a document that isn't a JSON object", func(r *monitortest.Relay) { r.Document = `null` }, "", 0,
			"the relay's document isn't a JSON object"},
		{"the accepted kind refused", func(r *monitortest.Relay) {
			r.Refusals[acceptedKind] = "blocked: not on this relay [kinds]"
		}, "", 1, "the relay refused the canary event (blocked)"},
		{"the accepted kind taken but not kept", func(r *monitortest.Relay) { r.Forgets = true }, "", 1,
			"the relay didn't give the canary event back"},
		{"the refused kind taken", func(r *monitortest.Relay) { delete(r.Refusals, refusedKind) }, "", 2,
			"the relay took a kind its policy refuses"},
		{"the refused kind refused for another reason", func(r *monitortest.Relay) {
			r.Refusals[refusedKind] = "invalid: a tag the relay doesn't take [tags@x]"
		}, "", 2, "the relay refused the kind with another reason than its profile's (invalid)"},
		{"the refused kind refused with no reason a client reads", func(r *monitortest.Relay) {
			r.Refusals[refusedKind] = "no thanks"
		}, "", 2, "the relay refused the kind with another reason than its profile's (no reason a client reads)"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			r := monitortest.NewRelay()
			r.Refusals[refusedKind] = refusal().String()
			test.set(r)
			r.Serve(t)
			canary := relayCanaries(t, r, newClock(), test.wantName)[test.canary]
			if err := checked(canary); err == nil || err.Error() != test.wantWords {
				t.Errorf("%s: got %v, want %q", canary.Name, err, test.wantWords)
			}
		})
	}
}

func TestARelayCanaryFailsWhenNoRelayAnswers(t *testing.T) {
	r := monitortest.NewRelay().Serve(t)
	gone := relayOf(r, newClock())
	gone.URL = "ws://[::1]:1/"
	accepted, err := monitor.Accepted("relay.accepted", gone, acceptedKind)
	if err != nil {
		t.Fatal(err)
	}
	if err := checked(accepted); err == nil || err.Error() != "the relay took no connection" {
		t.Errorf("got %v, want the relay took no connection", err)
	}
}

func TestTheRelaysCanariesRefuseWhatTheyCantRunWith(t *testing.T) {
	good := monitor.Relay{URL: "wss://relay.example.org/", Dial: ws.DialOptions{Options: ws.Options{MaxMessage: 1}},
		Signer: monitorKey()}
	withURL := func(url string) monitor.Relay { r := good; r.URL = url; return r }
	tests := []struct {
		name string
		make func() (monitor.Canary, error)
	}{
		{"no message limit", func() (monitor.Canary, error) {
			r := good
			r.Dial.MaxMessage = 0
			return monitor.Accepted("relay.accepted", r, acceptedKind)
		}},
		{"no signer", func() (monitor.Canary, error) {
			r := good
			r.Signer = nil
			return monitor.Refused("relay.refused", r, refusedKind, refusal())
		}},
		{"a lifetime below zero", func() (monitor.Canary, error) {
			r := good
			r.Lifetime = -1
			return monitor.Accepted("relay.accepted", r, acceptedKind)
		}},
		{"cleartext to a name", func() (monitor.Canary, error) {
			return monitor.Accepted("relay.accepted", withURL("ws://relay.example.org/"), acceptedKind)
		}},
		{"a kind out of range", func() (monitor.Canary, error) {
			return monitor.Accepted("relay.accepted", good, 70000)
		}},
		{"an accepted kind relays pass on and never store", func() (monitor.Canary, error) {
			return monitor.Accepted("relay.accepted", good, 20001)
		}},
		{"a refusal no relay gives", func() (monitor.Canary, error) {
			return monitor.Refused("relay.refused", good, refusedKind, nostr.Reason{Code: "nope", Words: "x"})
		}},
		{"no name", func() (monitor.Canary, error) { return monitor.Accepted("", good, acceptedKind) }},
		{"a document over cleartext to a name", func() (monitor.Canary, error) {
			return monitor.NIP11("relay.nip11", "http://relay.example.org/", "", nil)
		}},
		{"a document at a URL with user info", func() (monitor.Canary, error) {
			return monitor.NIP11("relay.nip11", "https://someone@relay.example.org/", "", nil)
		}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if _, err := test.make(); !errors.Is(err, monitor.ErrOptions) {
				t.Errorf("got %v, want ErrOptions", err)
			}
		})
	}
}
