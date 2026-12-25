package quota_test

import (
	"strconv"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/chain"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
	"github.com/noidme-git/NamusKit/relay/policy/quota"
)

// The tests drive the rules as a relay's write-policy plugin does: a chain decides each event on the facts the relay
// keeps, then commits what it decided, one event at a time.

// noon is when the tests' first day reaches noon, in UTC.
var noon = time.Date(2026, 12, 1, 12, 0, 0, 0, time.UTC)

// The people who send the relay events, each from a network of their own.
var (
	alice = policytest.NewSender("alice")
	bob   = policytest.NewSender("bob")
)

// atHome is the sender whose key seed works out, on a home network that others share.
func atHome(seed string) policytest.Sender {
	s := policytest.NewSender(seed)
	s.Source.Network = "network:home"
	return s
}

// itemKind is the addressable kind of the items the tests' rules count.
const itemKind nostr.Kind = 30402

// item is an item at d in category, its version made at made, with more tags.
func item(d, category string, made time.Time, more ...[]string) nostr.Event {
	tags := append([][]string{{"d", d}, {"t", category}}, more...)
	return nostr.Event{CreatedAt: made.Unix(), Kind: itemKind, Tags: tags, Content: "an item"}
}

// status is a status tag: "sold" and "closed" take no slot.
func status(value string) []string {
	return []string{"status", value}
}

// publishedAt is a published_at tag giving at.
func publishedAt(at time.Time) []string {
	return []string{"published_at", strconv.FormatInt(at.Unix(), 10)}
}

// expiring is an expiration tag giving at (NIP-40).
func expiring(at time.Time) []string {
	return []string{"expiration", strconv.FormatInt(at.Unix(), 10)}
}

// reader reads versions as the tests' program does: the category of the slot a version takes, and when it says its
// item was first published.
var reader = quota.Reader{Category: categoryOf, Published: publishedOf}

// categoryOf is the category of the slot a version takes as the tests' program reads it: the one its t tag names,
// none once its status says it's sold or closed.
func categoryOf(ev nostr.Event) string {
	if statuses := ev.TagValues("status"); len(statuses) > 0 && (statuses[0] == "sold" || statuses[0] == "closed") {
		return ""
	}
	if categories := ev.TagValues("t"); len(categories) > 0 {
		return categories[0]
	}
	return ""
}

// publishedOf is when a version says its item was first published, as the tests' program reads it: the date its
// published_at tag gives.
func publishedOf(ev nostr.Event) time.Time {
	if dates := ev.TagValues("published_at"); len(dates) > 0 {
		if seconds, err := strconv.ParseInt(dates[0], 10, 64); err == nil {
			return time.Unix(seconds, 0).UTC()
		}
	}
	return time.Time{}
}

// addressOf is the address of sender's item at d.
func addressOf(sender policytest.Sender, d string) nostr.Address {
	return nostr.Address{Kind: itemKind, PubKey: sender.Signer.PublicKey(), Identifier: d}
}

// atMost is a cap of n, as a configuration gives one.
func atMost(n int) *int {
	return &n
}

// newQuota makes the Quota c configures, reading items with reader, failing the test when it's refused.
func newQuota(t *testing.T, c quota.QuotaConfig) *quota.Quota {
	t.Helper()
	q, err := quota.NewQuota(c, reader)
	if err != nil {
		t.Fatalf("NewQuota: %v", err)
	}
	return q
}

// relay is a chain of rules and the facts it decides on, as a relay's write-policy plugin keeps them.
type relay struct {
	chain *chain.Chain
	facts *policytest.Facts
	now   time.Time // the time of the event the relay decided last, which its facts' clock shows
}

// newRelay makes the relay that runs rules, in order, giving rule references, with facts that know nothing yet.
func newRelay(t *testing.T, rules ...policy.Rule) *relay {
	t.Helper()
	c, err := chain.New(rules, chain.Options{RuleRefs: true})
	if err != nil {
		t.Fatalf("chain.New: %v", err)
	}
	r := &relay{chain: c, facts: &policytest.Facts{}}
	r.facts.Now = func() time.Time { return r.now }
	return r
}

// send decides in and commits what was decided, as the relay does, and gives the answer its sender reads: "" for an
// acceptance.
func (r *relay) send(in policy.Input) string {
	r.now = in.Now
	d := r.chain.Decide(in, r.facts)
	r.chain.Commit(in, d, r.facts)
	return d.String()
}

// step is one event a test sends, and the answer it expects.
type step struct {
	name string
	in   policy.Input
	want string
}

// play sends each step's event in order, checking each answer.
func (r *relay) play(t *testing.T, steps []step) {
	t.Helper()
	for _, s := range steps {
		if got := r.send(s.in); got != s.want {
			t.Errorf("%s: got %q, want %q", s.name, got, s.want)
		}
	}
}

// refuser is a rule that refuses, blocked, each item at its d, as a rule after the quota in a chain may refuse what the
// quota passed.
type refuser struct {
	d string
}

// ID names the rule in its chain.
func (r refuser) ID() string {
	return "refuser"
}

// Check refuses an item at r.d.
func (r refuser) Check(in policy.Input, _ policy.Facts) (policy.Verdict, bool) {
	if ds := in.Event.TagValues("d"); len(ds) == 0 || ds[0] != r.d {
		return policy.Verdict{}, false
	}
	return policy.Verdict{Action: policy.Reject, Reason: nostr.Reason{Code: nostr.CodeBlocked, Words: "refused",
		Rule: "refuser"}}, true
}
