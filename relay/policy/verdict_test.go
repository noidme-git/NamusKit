package policy_test

import (
	"errors"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
)

func TestVerdictText(t *testing.T) {
	tests := []struct {
		name    string
		verdict policy.Verdict
		want    string
	}{
		{"an acceptance has no text", policy.Verdict{Action: policy.Accept}, ""},
		{"a refusal with no rule",
			policy.Verdict{Action: policy.Reject, Reason: nostr.Reason{Code: nostr.CodeBlocked,
				Words: "kind 7 is not accepted by this relay"}},
			"blocked: kind 7 is not accepted by this relay"},
		{"a refusal with its rule and field",
			policy.Verdict{Action: policy.Reject, Reason: nostr.Reason{Code: nostr.CodeInvalid,
				Words: "the text holds contact details", Rule: "content.phone", Field: "content"}},
			"invalid: the text holds contact details [content.phone@content]"},
		{"a refusal with a retry",
			policy.Verdict{Action: policy.Reject, Reason: nostr.Reason{Code: nostr.CodeRateLimited,
				Words: "slow down", Rule: "rate.network", Retry: 1500 * time.Millisecond}},
			"rate-limited: slow down [rate.network retry=2]"},
		{"a shadow refusal",
			policy.Verdict{Action: policy.ShadowReject, Reason: nostr.Reason{Code: nostr.CodeBlocked,
				Words: "banned", Rule: "bans.key"}},
			"blocked: banned [bans.key]"},
		{"a hold, in the default words",
			policy.Verdict{Action: policy.Hold, Reason: nostr.Reason{Code: nostr.CodeRestricted,
				Words: policy.DefaultHeldWords, Rule: "hold.new-key"}},
			"restricted: held for review [hold.new-key]"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := test.verdict.String(); got != test.want {
				t.Errorf("got %q, want %q", got, test.want)
			}
		})
	}
}

func TestHoldFor(t *testing.T) {
	tests := []struct {
		why  string
		want string
	}{
		{"new-key", "restricted: held for review [hold.new-key]"},
		{"price.outlier", "restricted: held for review [hold.price.outlier]"},
	}
	for _, test := range tests {
		t.Run(test.why, func(t *testing.T) {
			got := policy.HoldFor(test.why)
			if got.Action != policy.Hold || got.String() != test.want {
				t.Errorf("got %v %q, want a hold, %q", got.Action, got.String(), test.want)
			}
			if err := got.Validate(); err != nil {
				t.Errorf("refused with %v", err)
			}
		})
	}
	if err := policy.HoldFor("").Validate(); !errors.Is(err, policy.NotAVerdict) {
		t.Errorf("a hold that says no why: got %v, want %v", err, policy.NotAVerdict)
	}
}

func TestVerdictValidate(t *testing.T) {
	refused := nostr.Reason{Code: nostr.CodeBlocked, Words: "not here", Rule: "kinds"}
	held := nostr.Reason{Code: nostr.CodeRestricted, Words: policy.DefaultHeldWords, Rule: "hold.new-key"}
	tests := []struct {
		name    string
		verdict policy.Verdict
		valid   bool
	}{
		{"an acceptance", policy.Verdict{Action: policy.Accept}, true},
		{"a refusal", policy.Verdict{Action: policy.Reject, Reason: refused}, true},
		{"a refusal with no rule", policy.Verdict{Action: policy.Reject,
			Reason: nostr.Reason{Code: nostr.CodeInvalid, Words: "bad created_at"}}, true},
		{"a shadow refusal", policy.Verdict{Action: policy.ShadowReject, Reason: refused}, true},
		{"a hold", policy.Verdict{Action: policy.Hold, Reason: held}, true},

		{"the zero verdict", policy.Verdict{}, false},
		{"an action there isn't", policy.Verdict{Action: "drop", Reason: refused}, false},
		{"an acceptance with a reason", policy.Verdict{Action: policy.Accept, Reason: refused}, false},
		{"a refusal with no reason", policy.Verdict{Action: policy.Reject}, false},
		{"a refusal a client can't read", policy.Verdict{Action: policy.Reject,
			Reason: nostr.Reason{Code: nostr.CodeBlocked, Words: "two\nlines"}}, false},
		{"a refusal with a field and no rule", policy.Verdict{Action: policy.Reject,
			Reason: nostr.Reason{Code: nostr.CodeInvalid, Words: "too long", Field: "content"}}, false},
		{"a refusal that says the relay has it", policy.Verdict{Action: policy.Reject,
			Reason: nostr.Reason{Code: nostr.CodeDuplicate, Words: "have it"}}, false},
		{"a refusal that says no one was listening", policy.Verdict{Action: policy.ShadowReject,
			Reason: nostr.Reason{Code: nostr.CodeMuted, Words: "kept quiet"}}, false},
		{"a refusal that reads as a hold", policy.Verdict{Action: policy.Reject, Reason: held}, false},
		{"a hold of another code", policy.Verdict{Action: policy.Hold,
			Reason: nostr.Reason{Code: nostr.CodeBlocked, Words: "wait", Rule: "hold.new-key"}}, false},
		{"a hold with no rule", policy.Verdict{Action: policy.Hold,
			Reason: nostr.Reason{Code: nostr.CodeRestricted, Words: "wait"}}, false},
		{"a hold outside the hold family", policy.Verdict{Action: policy.Hold,
			Reason: nostr.Reason{Code: nostr.CodeRestricted, Words: "wait", Rule: "price.outlier"}}, false},
		{"a hold that says no why", policy.Verdict{Action: policy.Hold,
			Reason: nostr.Reason{Code: nostr.CodeRestricted, Words: "wait", Rule: "hold."}}, false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			err := test.verdict.Validate()
			if test.valid && err != nil {
				t.Errorf("refused with %v", err)
			}
			if !test.valid && !errors.Is(err, policy.NotAVerdict) {
				t.Errorf("got %v, want %v", err, policy.NotAVerdict)
			}
		})
	}
}
