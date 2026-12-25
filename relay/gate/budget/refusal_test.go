package budget_test

import (
	"errors"
	"reflect"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/gate/budget"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// refusals are every refusal the budget gives.
var refusals = []budget.Refusal{budget.TooManyConnections, budget.TooManyFilters, budget.TooManyValues,
	budget.NotACell, budget.TooManySubscriptions, budget.ReadsTooFast, budget.TooManyWraps, budget.TooManyReports,
	budget.TooManyNewKeys}

// A decision's reason is what a relay sends with a refusal: restricted for what no wait lifts, and rate-limited for a
// pace, with the wait as its retry hint; the refusal is its rule, which a client words in its user's language, and
// each reads back as it was written. With no words from a profile, each refusal has the package's own. A decision
// that refuses nothing has no reason, and a refusal the package doesn't give is restricted, with no rule.
func TestWordsReason(t *testing.T) {
	tests := []struct {
		decision budget.Decision
		want     string
	}{
		{budget.Decision{Refusal: budget.TooManyConnections},
			"restricted: too many connections from this network [budget.connections]"},
		{budget.Decision{Refusal: budget.TooManyFilters}, "restricted: too many filters in one request [budget.filters]"},
		{budget.Decision{Refusal: budget.TooManyValues},
			"restricted: too many values in one filter [budget.values]"},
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
			reason := budget.Words(nil).Reason(test.decision)
			if got := reason.String(); got != test.want {
				t.Errorf("Reason = %q, want %q", got, test.want)
			}
			if err := reason.Validate(); err != nil {
				t.Errorf("Reason doesn't read back: %v", err)
			}
		})
	}
	t.Run("none", func(t *testing.T) {
		if got := budget.Words(nil).Reason(budget.Decision{}); got != (nostr.Reason{}) {
			t.Errorf("Reason = %+v, want none", got)
		}
	})
	t.Run("a refusal the package doesn't give", func(t *testing.T) {
		got := budget.Words(nil).Reason(budget.Decision{Refusal: "budget.everything", Retry: time.Second})
		if want := (nostr.Reason{Code: nostr.CodeRestricted, Words: "refused"}); got != want {
			t.Errorf("Reason = %+v, want %+v", got, want)
		}
	})
}

// A profile's words word the refusals it names in place of the package's, and leave the code, the rule and a pace's
// retry as they are; a refusal it doesn't name keeps the package's own words.
func TestWordsFromAProfile(t *testing.T) {
	words := budget.Words{
		budget.TooManyValues: "split the list over more filters",
		budget.ReadsTooFast:  "slow down",
	}
	tests := []struct {
		name     string
		decision budget.Decision
		want     nostr.Reason
	}{
		{"a refusal the profile words", budget.Decision{Refusal: budget.TooManyValues},
			nostr.Reason{Code: nostr.CodeRestricted, Words: "split the list over more filters", Rule: "budget.values"}},
		{"a pace the profile words", budget.Decision{Refusal: budget.ReadsTooFast, Retry: 3 * time.Second},
			nostr.Reason{Code: nostr.CodeRateLimited, Words: "slow down", Rule: "budget.reads", Retry: 3 * time.Second}},
		{"a refusal the profile doesn't word", budget.Decision{Refusal: budget.TooManyFilters},
			nostr.Reason{Code: nostr.CodeRestricted, Words: "too many filters in one request", Rule: "budget.filters"}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := words.Reason(test.decision); got != test.want {
				t.Errorf("Reason = %+v, want %+v", got, test.want)
			}
		})
	}
}

// A profile names a refusal by its id, as a reason gives its rule: a Refusal reads each id the budget gives, and
// refuses any other with UnknownRefusal, so words for a refusal the budget doesn't give are refused at their path
// rather than never sent.
func TestRefusalIDs(t *testing.T) {
	for _, refusal := range refusals {
		var got budget.Refusal
		if err := got.UnmarshalText([]byte(refusal)); err != nil || got != refusal {
			t.Errorf("UnmarshalText(%q) = %q, %v; want the refusal", refusal, got, err)
		}
	}
	for _, id := range []string{"budget.everything", "read.login", "Budget.values", "budget.values ", ""} {
		var got budget.Refusal
		if err := got.UnmarshalText([]byte(id)); !errors.Is(err, budget.UnknownRefusal) || got != "" {
			t.Errorf("UnmarshalText(%q) = %q, %v; want UnknownRefusal", id, got, err)
		}
	}

	t.Run("words, as a profile gives them", func(t *testing.T) {
		var words budget.Words
		if err := strict.Decode([]byte(`{"budget.values": "split it", "budget.new-keys": "wait a day"}`),
			&words); err != nil {
			t.Fatalf("reading the words: %v", err)
		}
		want := budget.Words{budget.TooManyValues: "split it", budget.TooManyNewKeys: "wait a day"}
		if !reflect.DeepEqual(words, want) {
			t.Errorf("the words read as %v, want %v", words, want)
		}
		err := strict.Decode([]byte(`{"budget.values": "split it", "budget.everything": "no"}`), &words)
		var got strict.Errors
		if !errors.As(err, &got) ||
			!reflect.DeepEqual(got, strict.Errors{{Path: `$["budget.everything"]`, Problem: budget.UnknownRefusal}}) {
			t.Errorf("words for a refusal the budget doesn't give: %v; want UnknownRefusal at its path", err)
		}
	})
}
