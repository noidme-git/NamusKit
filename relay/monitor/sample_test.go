package monitor_test

import (
	"os"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/monitor"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// The neutral sample instance, beside the other templates.
const sampleFile = "../templates/instance/sample.json"

// The format's sample is an instance the monitor can check: ForInstance makes a canary for each module it runs that
// people reach, and NotifierFor the webhook its alerts go by, from a setup that gives what the file doesn't.
func TestTheSampleInstanceCanBeMonitored(t *testing.T) {
	data, err := os.ReadFile(sampleFile)
	if err != nil {
		t.Fatal(err)
	}
	inst, err := instance.Parse(data)
	if err != nil {
		t.Fatalf("the format refuses its sample: %v", err)
	}
	setup := sampleSetup(newClock(), ws.DialOptions{}, nil)
	setup.Secret = secretsOf(t, map[string]string{"#secret:alerts-webhook": "https://hooks.example.org/alerts"})
	canaries, err := monitor.ForInstance(inst, setup)
	if err != nil {
		t.Fatalf("ForInstance: %v", err)
	}
	want := []string{"relay.nip11", "relay.accepted", "relay.refused", "gate.login", "search.listing", "blob.head",
		"push.hello.sample"}
	if got := namesOf(canaries); !slices.Equal(got, want) {
		t.Errorf("got canaries %q, want %q", got, want)
	}
	notifier, err := monitor.NotifierFor(inst, setup)
	if _, isWebhook := notifier.(*monitor.Webhook); err != nil || !isWebhook {
		t.Errorf("NotifierFor gave %T, %v: want the sample's webhook", notifier, err)
	}
}
