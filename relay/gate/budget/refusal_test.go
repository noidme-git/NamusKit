package budget_test

import (
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/gate/budget"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// A decision's reason is what a relay sends with a refusal: restricted for what no wait lifts, and rate-limited for a
// pace, with the wait as its retry hint; the refusal is its rule, which a client words in its user's language, and
// each reads back as it was written. A decision that refuses nothing has no reason.
func TestDecisionReason(t *testing.T) {
	tests := []struct {
		decision budget.Decision
		want     string
	}{
		{budget.Decision{Refusal: budget.TooManyConnections},
			"restricted: too many connections from this network [budget.connections]"},
		{budget.Decision{Refusal: budget.TooManyFilters}, "restricted: too many filters in one request [budget.filters]"},
		{budget.Decision{Refusal: budget.TooManyValues},
			"restricted: too many values in one of a filter's lists [budget.values]"},
		{budget.Decision{Refusal: budget.NotACell}, "restricted: a #g value that isn't a geohash cell [budget.cell]"},
		{budget.Decision{Refusal: budget.TooManySubscriptions},
			"restricted: too many subscriptions open on this connection [budget.subscriptions]"},
		{budget.Decision{Refusal: budget.ReadsTooFast, Retry: 250 * time.Millisecond},
			"rate-limited: reading too fast from this network [budget.reads retry=1]"},
		{budget.Decision{Refusal: budget.ReadsTooFast, Retry: 90 * time.Second},
			"rate-limited: reading too fast from this network [budget.reads retry=90]"},
		{budget.Decision{Refusal: budget.TooManyWraps, Retry: 30 * time.Second},
			"rate-limited: sending gift wraps too fast [budget.wraps retry=30]"},
		{budget.Decision{Refusal: budget.TooManyReports, Retry: 288 * time.Minute},
			"rate-limited: sending reports too fast [budget.reports retry=17280]"},
		{budget.Decision{Refusal: budget.TooManyNewKeys, Retry: 10 * 24 * time.Hour},
			"rate-limited: too many new keys [budget.new-keys retry=864000]"},
	}
	for _, test := range tests {
		t.Run(string(test.decision.Refusal), func(t *testing.T) {
			reason := test.decision.Reason()
			if got := reason.String(); got != test.want {
				t.Errorf("Reason = %q, want %q", got, test.want)
			}
			if err := reason.Validate(); err != nil {
				t.Errorf("Reason doesn't read back: %v", err)
			}
		})
	}
	t.Run("none", func(t *testing.T) {
		if got := (budget.Decision{}).Reason(); got != (nostr.Reason{}) {
			t.Errorf("Reason = %+v, want none", got)
		}
	})
}
