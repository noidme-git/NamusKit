package main

import (
	"net/http"
	"net/netip"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/seal"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// TestTheLogHoldsNoKeyAddressCellOrWordOfASession runs the program through a session that reaches each line a round
// logs: it starts, makes and checks each canary the instance asks for, logs in to the gate, lists a listing in a cell
// and searches for its word, finds the blob server failing, and alerts by a webhook that refuses the alert; then it's
// stopped. The session carries the monitor's key, the operator's, the secrets' values, the canaries' events and the
// search's words, and the modules' address; the log holds none of them, but canary names, counts and fixed words.
func TestTheLogHoldsNoKeyAddressCellOrWordOfASession(t *testing.T) {
	m := serveModules(t)
	m.hookStatus.Store(http.StatusServiceUnavailable)
	f := writeFiles(t, canaries(webhookAlerts))
	p := startProgram(t, m, "-instance", f.instance, "-state", f.state, "-refusal", refusal, "-blob", canaryBlob,
		"-push", f.push)
	if text := postedAlert(t, m, p); !strings.HasPrefix(text, "blob.head is failing since ") {
		t.Errorf("alerted %q, want blob.head failing", text)
	}
	status, log := p.stop(t)
	if status != 0 {
		t.Errorf("exited %d once stopped, want 0; it wrote:\n%s", status, log)
	}
	// The lines the session reaches, so a log that held nothing at all can't pass for a log that holds nothing
	// private.
	for _, want := range []string{"relay-monitor: checking 7 canaries every 1h0m0s\n",
		"relay-monitor: monitor: blob.head is failing\n",
		"relay-monitor: monitor: 1 alerts not told (the notifier failed); telling them after the next round\n",
		"relay-monitor: stopped\n"} {
		if !strings.Contains(log, want) {
			t.Errorf("wrote %q, want a line %q", log, want)
		}
	}

	never := &testkit.Never{}
	monitorKey := nostrtest.NewSigner("monitor").PublicKey()
	never.Key("the monitor's secret key", keyText())
	never.Key("the monitor's key", monitorKey)
	never.Key("the operator's key", operator().PublicKey())
	npubs := map[string]string{"the monitor's npub": monitorKey, "the operator's npub": operator().PublicKey()}
	for name, key := range npubs {
		npub, err := seal.EncodeNPub(key)
		if err != nil {
			t.Fatal(err)
		}
		never.Text(name, npub)
	}
	never.Text("a secret's value", hiddenWord)
	never.Text("the gate's challenge", m.relay.Challenge)
	never.Cell("the canary listing's cell", "u4pruy")
	never.Key("the canary blob's hash", canaryBlob)
	never.Address("the modules' address", netip.MustParseAddrPort(m.address).Addr())
	events := m.relay.Events()
	if len(events) == 0 {
		t.Fatal("the relay kept none of the canaries' events")
	}
	for _, e := range events {
		never.Event("a canary's event", e.ID, e.Sig, e.PubKey, e.Tags, e.Content)
	}
	searched := 0
	for drained := false; !drained; {
		select {
		case filter := <-m.search.Filters:
			if filter.Search != nil {
				never.Text("a search's word", *filter.Search)
				searched++
			}
		default:
			drained = true
		}
	}
	if searched == 0 {
		t.Fatal("the search relay was asked for no word")
	}
	never.Check(t, log)
}
