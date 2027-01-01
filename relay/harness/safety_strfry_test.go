//go:build harness

package harness_test

import (
	"testing"

	"github.com/noidme-git/NamusKit/relay/harness"
)

// The safety flows (safety_e2e_test.go) on strfry, which runs relay-policy as its plugin, its ban list the file the
// executor bans in.

// strfrySafetyRelay is strfry behind the write policy safetyProfile, as the harness starts it.
func strfrySafetyRelay(t *testing.T) safetyRelay {
	t.Helper()
	return servedSafetyRelay(t, harness.Start(t, harness.Options{Profile: []byte(safetyProfile)}))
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
