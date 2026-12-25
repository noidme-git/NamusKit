package monitor_test

import (
	"context"

	"github.com/noidme-git/NamusKit/relay/monitor"
	"github.com/noidme-git/NamusKit/relay/monitor/monitortest"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// maxMessage is the longest message the tests' canaries read.
const maxMessage = 1 << 16

// monitorKey signs the tests' canary events and logins: the monitor's own key.
func monitorKey() nostrtest.Signer {
	return nostrtest.NewSigner("monitor")
}

// relayOf is how the tests' canaries reach r: on c, signing with the monitor's key.
func relayOf(r *monitortest.Relay, c monitor.Clock) monitor.Relay {
	return monitor.Relay{URL: r.URL, Dial: ws.DialOptions{Options: ws.Options{MaxMessage: maxMessage, Clock: c}},
		Signer: monitorKey()}
}

// checked runs canary's check once and gives its error.
func checked(canary monitor.Canary) error {
	return canary.Check(context.Background())
}
