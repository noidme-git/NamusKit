package contract_test

import (
	"fmt"
	"testing"

	"github.com/noidme-git/NamusKit/relay/contract"
)

func TestStatesAndOutcomesNameThemselves(t *testing.T) {
	tests := []struct {
		value fmt.Stringer
		want  string
	}{
		{contract.SafetyPending, "pending"},
		{contract.SafetyVerdict{}.State, "pending"},
		{contract.SafetyClean, "clean"},
		{contract.SafetyFlagged, "flagged"},
		{contract.SafetyBlocked, "blocked"},
		{contract.SafetyState(9), "unknown"},
		{contract.PushAccepted, "accepted"},
		{contract.PushDeviceGone, "device-gone"},
		{contract.PushRefused, "refused"},
		{contract.PushRetryLater, "retry-later"},
		{contract.PushResult{}.Outcome, "unknown"},
	}
	for _, test := range tests {
		if got := test.value.String(); got != test.want {
			t.Errorf("%#v: %q, want %q", test.value, got, test.want)
		}
	}
}
