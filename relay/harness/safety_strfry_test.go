//go:build harness

package harness_test

import (
	"os"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/executor"
	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/harness"
	"github.com/noidme-git/NamusKit/relay/relaylink"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// The safety flows (safety_e2e_test.go) on strfry, which runs relay-policy as its plugin, its ban list the file the
// executor bans in.

// strfrySafetyRelay is strfry behind the write policy safetyProfile, as the harness starts it: followed over its
// socket, its stored events read through its own scan, and its store changed by its own commands, in its container.
// The facts are a store of the test's, beside the plugin's own, which only the plugin opens.
func strfrySafetyRelay(t *testing.T) safetyRelay {
	t.Helper()
	relay := harness.Start(t, harness.Options{Profile: []byte(safetyProfile)})
	// docker finds its server by the test's environment.
	command, environment := relay.Command(t), os.Environ()
	live := succeeded(follow.NewSocketSource(relay.URL(), follow.SocketOptions{
		Dial: ws.DialOptions{Options: ws.Options{MaxMessage: longestMessage}}}))(t)
	scan := append(command[:len(command):len(command)], "scan")
	stored := succeeded(follow.NewScanSource(scan, follow.ScanOptions{MaxLine: longestMessage, Env: environment}))(t)
	return safetyRelay{publish: relay.Publish, read: relay.Read,
		link: relaylink.Link{Live: live, Stored: stored}, url: relay.URL(), scan: scan,
		store:   succeeded(executor.NewStrfry(command, executor.StrfryOptions{Env: environment}))(t),
		banList: relay.BanList(), facts: openFacts(t, relay.BanList(), wallClock{}), clock: wallClock{}, pass: time.Sleep}
}

func TestStrfryCarriesAReportToItsCaseAndBack(t *testing.T) {
	reportFlow(t, strfrySafetyRelay(t))
}

func TestStrfryForgetsAKeyThatAsksToVanish(t *testing.T) {
	vanishFlow(t, strfrySafetyRelay(t))
}

func TestStrfryStopsServingAListingEnoughPeopleReport(t *testing.T) {
	crowdFlow(t, strfrySafetyRelay(t))
}

func TestStrfryAlertsASavedSearchOnceEachWindow(t *testing.T) {
	alertFlow(t, strfrySafetyRelay(t))
}

func TestStrfrysGiftWrapProvesOnePush(t *testing.T) {
	proofFlow(t, strfrySafetyRelay(t))
}

func TestStrfryPassesEveryCanaryAndAStoppedModuleAlertsOnce(t *testing.T) {
	canaryFlow(t, strfrySafetyRelay(t))
}
