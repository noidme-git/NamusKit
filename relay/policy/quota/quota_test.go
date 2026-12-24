package quota_test

import (
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy/quota"
)

// counted are the kinds the tests' quotas count.
var counted = []nostr.Kind{itemKind}

func TestQuotaCapsEachKeysLiveItemsInACategory(t *testing.T) {
	r := newRelay(t, newQuota(t, quota.QuotaConfig{Kinds: counted, ActivePerCategory: atMost(2)}))
	minute := func(n int) time.Time { return noon.Add(time.Duration(n) * time.Minute) }
	r.play(t, []step{
		{"alice's first bike", alice.Input(item("one", "bikes", minute(0)), minute(0)), ""},
		{"her second", alice.Input(item("two", "bikes", minute(1)), minute(1)), ""},
		{"a third, over the cap", alice.Input(item("three", "bikes", minute(2)), minute(2)),
			"blocked: too many live items in this category [quota.active]"},
		{"a lamp, in a category of its own", alice.Input(item("lamp", "lamps", minute(3)), minute(3)), ""},
		{"bob's bike: each key has its own slots", bob.Input(item("one", "bikes", minute(4)), minute(4)), ""},
		{"an edit of a live bike keeps the slot it holds", alice.Input(item("one", "bikes", minute(5)), minute(5)),
			""},
		{"a live bike moved to lamps takes a lamp slot, freeing its bike slot",
			alice.Input(item("two", "lamps", minute(6)), minute(6)), ""},
		{"so the third bike fits now", alice.Input(item("three", "bikes", minute(7)), minute(7)), ""},
		{"and a lamp no longer does", alice.Input(item("desk", "lamps", minute(8)), minute(8)),
			"blocked: too many live items in this category [quota.active]"},
		{"an event of a kind the quota doesn't count", alice.Input(nostr.Event{CreatedAt: minute(9).Unix(), Kind: 1,
			Content: "a note"}, minute(9)), ""},
	})
	if _, kept := r.facts.Address(addressOf(alice, "desk")); kept {
		t.Error("the refused lamp's address is kept: a refused event commits nothing")
	}
}
