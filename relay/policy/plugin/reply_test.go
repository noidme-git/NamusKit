package plugin_test

import (
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/plugin"
)

func TestReply(t *testing.T) {
	const id = "4f1c0d8a6b2e9f3c7a5d1e0b8c6f4a2d9e7b5c3a1f0e8d6c4b2a0f9e7d5c3b1a"
	tests := []struct {
		name string
		id   string
		v    policy.Verdict
		want string
	}{
		{"an acceptance", id, policy.Verdict{Action: policy.Accept},
			`{"id":"` + id + `","action":"accept"}` + "\n"},
		{"a refusal", id, policy.Verdict{Action: policy.Reject, Reason: nostr.Reason{Code: nostr.CodeBlocked,
			Words: "kind 7 is not accepted"}},
			`{"id":"` + id + `","action":"reject","msg":"blocked: kind 7 is not accepted"}` + "\n"},
		{"a refusal with its rule and retry", id, policy.Verdict{Action: policy.Reject, Reason: nostr.Reason{
			Code: nostr.CodeRateLimited, Words: "slow down", Rule: "rate.network", Retry: 3 * time.Second}},
			`{"id":"` + id + `","action":"reject","msg":"rate-limited: slow down [rate.network retry=3]"}` + "\n"},
		{"a hold, which refuses the event for now", id, policy.HoldFor("new-key"),
			`{"id":"` + id + `","action":"reject","msg":"restricted: held for review [hold.new-key]"}` + "\n"},
		{"a refusal in silence, whose reason stays the relay's", id, policy.Verdict{Action: policy.ShadowReject,
			Reason: nostr.Reason{Code: nostr.CodeBlocked, Words: "banned", Rule: "bans.key"}},
			`{"id":"` + id + `","action":"shadowReject"}` + "\n"},
		{"words written as they are, but for what JSON escapes", id, policy.Verdict{Action: policy.Reject,
			Reason: nostr.Reason{Code: nostr.CodeBlocked, Words: `kinds <7> & "8" aren't accepted \ यहाँ नहीं`}},
			`{"id":"` + id + `","action":"reject","msg":"blocked: kinds <7> & \"8\" aren't accepted \\ यहाँ नहीं"}` +
				"\n"},
		{"a verdict that is none of the four, which keeps its event out", id, policy.Verdict{},
			`{"id":"` + id + `","action":"reject"}` + "\n"},
		{"an event the line didn't name", "", policy.Verdict{Action: policy.Reject, Reason: nostr.Reason{
			Code: nostr.CodeError, Words: "the relay's write policy failed"}},
			`{"id":"","action":"reject","msg":"error: the relay's write policy failed"}` + "\n"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := string(plugin.Reply(test.id, test.v)); got != test.want {
				t.Errorf("got  %s\nwant %s", got, test.want)
			}
		})
	}
}
