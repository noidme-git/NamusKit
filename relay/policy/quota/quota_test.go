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

func TestQuotaKeepsEachItemsFirstPublishedDate(t *testing.T) {
	moved := "blocked: an edit must keep the item's first published date [quota.published@published_at]"
	minute := func(n int) time.Time { return noon.Add(time.Duration(n) * time.Minute) }
	r := newRelay(t, newQuota(t, quota.QuotaConfig{Kinds: counted, PublishedAtFixed: true}))
	r.play(t, []step{
		{"a bike published at noon", alice.Input(item("one", "bikes", minute(0), publishedAt(noon)), minute(0)), ""},
		{"an edit keeping its date", alice.Input(item("one", "bikes", minute(1), publishedAt(noon)), minute(1)), ""},
		{"an edit moving it later, to the top of a search", alice.Input(item("one", "bikes", minute(2),
			publishedAt(minute(2))), minute(2)), moved},
		{"or earlier", alice.Input(item("one", "bikes", minute(3), publishedAt(minute(-60))), minute(3)), moved},
		{"or leaving it out", alice.Input(item("one", "bikes", minute(4)), minute(4)), moved},
		{"marking it sold moves it no more than an edit does", alice.Input(item("one", "bikes", minute(5),
			status("sold"), publishedAt(minute(5))), minute(5)), moved},
		{"a refused edit changes nothing: the first date still passes", alice.Input(item("one", "bikes", minute(6),
			status("sold"), publishedAt(noon)), minute(6)), ""},
		{"a version older than the newest, which the relay drops, has no opinion from the quota",
			alice.Input(item("one", "bikes", minute(1), publishedAt(minute(1))), minute(7)), ""},
		{"a new item says a date of its own", alice.Input(item("two", "bikes", minute(8), publishedAt(minute(8))),
			minute(8)), ""},
		{"each key's items keep their own dates", bob.Input(item("one", "bikes", minute(9), publishedAt(minute(9))),
			minute(9)), ""},
		{"an item whose first version said none says none", alice.Input(item("three", "bikes", minute(10)),
			minute(10)), ""},
		{"so a date added later moves it too", alice.Input(item("three", "bikes", minute(11),
			publishedAt(minute(11))), minute(11)), moved},
		{"once a deletion frees an item", alice.Input(deletion(minute(12), addressOf(alice, "one")), minute(12)), ""},
		{"its address takes a new item, with a date of its own", alice.Input(item("one", "bikes", minute(13),
			publishedAt(minute(13))), minute(13)), ""},
	})

	t.Run("without publishedAtFixed", func(t *testing.T) {
		r := newRelay(t, newQuota(t, quota.QuotaConfig{Kinds: counted, ActivePerCategory: atMost(5)}))
		r.play(t, []step{
			{"a bike", alice.Input(item("one", "bikes", minute(0), publishedAt(noon)), minute(0)), ""},
			{"an edit may move its date", alice.Input(item("one", "bikes", minute(1), publishedAt(minute(1))),
				minute(1)), ""},
		})
	})
}

func TestQuotaCapsEachItemsRenewals(t *testing.T) {
	again := "blocked: this item can't be renewed again [quota.renewals]"
	minute := func(n int) time.Time { return noon.Add(time.Duration(n) * time.Minute) }
	week := func(n int) time.Time { return noon.Add(time.Duration(n) * 7 * 24 * time.Hour) }
	r := newRelay(t, newQuota(t, quota.QuotaConfig{Kinds: counted, RenewalsPerAddress: atMost(1)}))
	r.play(t, []step{
		{"a bike that lasts a week", alice.Input(item("one", "bikes", minute(0), expiring(week(1))), minute(0)), ""},
		{"an edit keeping its expiry isn't a renewal", alice.Input(item("one", "bikes", minute(1),
			expiring(week(1))), minute(1)), ""},
		{"nor is one ending it sooner", alice.Input(item("one", "bikes", minute(2),
			expiring(week(1).Add(-time.Hour))), minute(2)), ""},
		{"its renewal", alice.Input(item("one", "bikes", minute(3), expiring(week(2))), minute(3)), ""},
		{"a second renewal is over the cap", alice.Input(item("one", "bikes", minute(4), expiring(week(3))),
			minute(4)), again},
		{"and so is a version that never lapses", alice.Input(item("one", "bikes", minute(5)), minute(5)), again},
		{"a version that takes no slot always passes", alice.Input(item("one", "bikes", minute(6), status("sold"),
			expiring(week(3))), minute(6)), ""},
		{"a deletion frees the item", alice.Input(deletion(minute(7), addressOf(alice, "one")), minute(7)), ""},
		{"so its address takes a new item", alice.Input(item("one", "bikes", minute(8), expiring(week(1))),
			minute(8)), ""},
		{"with renewals of its own", alice.Input(item("one", "bikes", minute(9), expiring(week(2))), minute(9)), ""},
		{"an item that never lapses", alice.Input(item("two", "bikes", minute(10)), minute(10)), ""},
		{"given an expiry, isn't renewed", alice.Input(item("two", "bikes", minute(11), expiring(week(1))),
			minute(11)), ""},
		{"an item that lapsed", alice.Input(item("three", "bikes", minute(12), expiring(minute(60))), minute(12)),
			""},
		{"is renewed after it lapsed", alice.Input(item("three", "bikes", minute(120), expiring(week(1))),
			minute(120)), ""},
		{"once", alice.Input(item("three", "bikes", minute(121), expiring(week(2))), minute(121)), again},
	})
}
