package listing_test

import (
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// now is when every event here is decided.
var now = time.Date(2027, 1, 1, 12, 0, 0, 0, time.UTC)

// seller sends every listing here.
var seller = policytest.NewSender("seller")

// listingKind is the kind of the made-up listings here: NIP-99's.
const listingKind nostr.Kind = 30402

// input is a listing of kind with tags, as the relay receives it from seller.
func input(kind nostr.Kind, tags ...[]string) policy.Input {
	all := append([][]string{{"d", "item-1"}, {"title", "An item"}}, tags...)
	return seller.Input(nostr.Event{CreatedAt: now.Unix(), Kind: kind, Tags: all, Content: "Details."}, now)
}

// check runs r on in with no facts, as a chain would.
func check(r policy.Rule, in policy.Input) (policy.Verdict, bool) {
	return r.Check(in, &policytest.Facts{})
}

// seeded is in, once the seeds of FuzzCheck hold its event: every unit test here checks its events through it.
func seeded(t *testing.T, in policy.Input) policy.Input {
	t.Helper()
	testkit.CheckSeeds(t, "FuzzCheck", in.Raw)
	return in
}

// refusal is the verdict that refuses an event as invalid, with words, by rule, at field.
func refusal(words, rule, field string) policy.Verdict {
	return policy.Verdict{Action: policy.Reject,
		Reason: nostr.Reason{Code: nostr.CodeInvalid, Words: words, Rule: rule, Field: field}}
}

// first is a rule's verdict, whether or not it gave one.
func first(v policy.Verdict, _ bool) policy.Verdict {
	return v
}
