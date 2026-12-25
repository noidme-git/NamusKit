package quota_test

import (
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
	"github.com/noidme-git/NamusKit/relay/policy/quota"
)

// The daily caps count each calendar day in UTC: what one day counted, the next starts again from nothing, at its
// midnight, and a refusal asks its sender to wait until then.

// day is the start of the tests' nth day: day(0) is the midnight before noon.
func day(n int) time.Time {
	return noon.Add(-12*time.Hour + time.Duration(n)*24*time.Hour)
}

// days is an age of n days, as a configuration gives one.
func days(n int) *config.Duration {
	age := config.Duration(time.Duration(n) * 24 * time.Hour)
	return &age
}

func TestQuotaCapsEachKeysNewItemsADay(t *testing.T) {
	over := func(retry string) string {
		return "rate-limited: too many new items today [quota.new retry=" + retry + "]"
	}
	r := newRelay(t, newQuota(t, quota.QuotaConfig{Kinds: counted, NewPerDay: atMost(2)}), refuser{d: "refused"})
	minute := func(n int) time.Time { return noon.Add(time.Duration(n) * time.Minute) }
	r.play(t, []step{
		{"alice's first item of the day", alice.Input(item("one", "bikes", minute(0)), minute(0)), ""},
		{"one a later rule refuses, which counts for nothing",
			alice.Input(item("refused", "bikes", minute(1)), minute(1)), "blocked: refused [refuser]"},
		{"her second", alice.Input(item("two", "bikes", minute(2)), minute(2)), ""},
		{"a third, over the cap until midnight", alice.Input(item("three", "bikes", minute(3)), minute(3)),
			over("43020")},
		{"an edit isn't a new item", alice.Input(item("one", "lamps", minute(4)), minute(4)), ""},
		{"bob's items count for him", bob.Input(item("one", "bikes", minute(5)), minute(5)), ""},
		{"a deletion frees an item", alice.Input(deletion(minute(6), addressOf(alice, "two")), minute(6)), ""},
		{"but takes nothing off the day's count", alice.Input(item("two", "bikes", minute(7)), minute(7)),
			over("42780")},
		{"a second before midnight", alice.Input(item("three", "bikes", day(1).Add(-time.Second)),
			day(1).Add(-time.Second)), over("1")},
		{"at midnight the day starts again", alice.Input(item("three", "bikes", day(1)), day(1)), ""},
		{"the item a deletion freed starts again too", alice.Input(item("two", "bikes", day(1).Add(time.Second)),
			day(1).Add(time.Second)), ""},
		{"and the day's cap holds", alice.Input(item("four", "bikes", day(1).Add(2*time.Second)),
			day(1).Add(2*time.Second)), over("86398")},
	})
}

func TestQuotaCapsANewKeysNewItemsADayMoreTightly(t *testing.T) {
	tight := func(retry string) string {
		return "rate-limited: too many new items today for a new key [quota.new-key retry=" + retry + "]"
	}
	r := newRelay(t, newQuota(t, quota.QuotaConfig{Kinds: counted, NewPerDay: atMost(3),
		NewKey: &quota.NewKeyQuota{YoungerThan: days(7), NewPerDay: atMost(1)}}))
	r.facts.Seen = map[string]time.Time{bob.Signer.PublicKey(): noon.Add(-8 * 24 * time.Hour)}
	weekOld := noon.Add(7 * 24 * time.Hour) // when alice's key, first seen at noon, stops being new
	r.play(t, []step{
		{"a key the relay never saw is new", alice.Input(item("one", "bikes", noon), noon), ""},
		{"so its second item today is over its cap", alice.Input(item("two", "bikes", noon), noon), tight("43200")},
		{"a key first seen eight days ago isn't", bob.Input(item("one", "bikes", noon), noon), ""},
		{"and has the day's cap", bob.Input(item("two", "bikes", noon), noon), ""},
		{"a new key's day starts again at midnight", alice.Input(item("two", "bikes", day(7)), day(7)), ""},
		{"and is over its cap a second before it's a week old",
			alice.Input(item("three", "bikes", weekOld.Add(-time.Second)), weekOld.Add(-time.Second)),
			tight("43201")},
		{"once it's a week old the key has the day's cap", alice.Input(item("three", "bikes", weekOld), weekOld),
			""},
	})
}

func TestQuotaCapsEachItemsEditsADay(t *testing.T) {
	over := func(retry string) string {
		return "rate-limited: too many edits to this item today [quota.edits retry=" + retry + "]"
	}
	r := newRelay(t, newQuota(t, quota.QuotaConfig{Kinds: counted, EditsPerAddressPerDay: atMost(1)}))
	minute := func(n int) time.Time { return noon.Add(time.Duration(n) * time.Minute) }
	r.play(t, []step{
		{"a new item isn't an edit", alice.Input(item("one", "bikes", minute(0)), minute(0)), ""},
		{"its first edit of the day", alice.Input(item("one", "bikes", minute(1)), minute(1)), ""},
		{"a second, over the cap until midnight", alice.Input(item("one", "bikes", minute(2)), minute(2)),
			over("43080")},
		{"marking it sold always passes", alice.Input(item("one", "bikes", minute(3), status("sold")), minute(3)),
			""},
		{"and counts, as putting it back on sale does, which is over the cap",
			alice.Input(item("one", "bikes", minute(4)), minute(4)), over("42960")},
		{"each item has its own cap", alice.Input(item("two", "bikes", minute(5)), minute(5)), ""},
		{"so another's edit passes", alice.Input(item("two", "bikes", minute(6)), minute(6)), ""},
		{"a deletion always passes", alice.Input(deletion(minute(7), addressOf(alice, "two")), minute(7)), ""},
		{"at midnight the day starts again", alice.Input(item("one", "bikes", day(1)), day(1)), ""},
	})
}

func TestQuotaCapsNewKeysFromEachNetworkADay(t *testing.T) {
	over := func(retry string) string {
		return "rate-limited: too many new keys from this network today [quota.network retry=" + retry + "]"
	}
	carol, dave, erin, frank := atHome("carol"), atHome("dave"), atHome("erin"), atHome("frank")
	r := newRelay(t, newQuota(t, quota.QuotaConfig{Kinds: counted, NewKeysPerNetworkPerDay: atMost(2)}),
		refuser{d: "refused"})
	imported := frank.Input(item("one", "bikes", noon), noon)
	imported.Source.Network = "" // an import comes from no client's network
	r.play(t, []step{
		{"carol's key, new, from home", carol.Input(item("one", "bikes", noon), noon), ""},
		{"a new key a later rule refuses counts for nothing", erin.Input(item("refused", "bikes", noon), noon),
			"blocked: refused [refuser]"},
		{"dave's, the second today", dave.Input(item("one", "bikes", noon), noon), ""},
		{"erin's, the third, is over the cap", erin.Input(item("one", "bikes", noon), noon), over("43200")},
		{"carol's key isn't new any more", carol.Input(item("two", "bikes", noon), noon), ""},
		{"a new key from another network", policytest.NewSender("erin").Input(item("two", "bikes", noon), noon),
			""},
		{"an event from no client's network counts for nothing", imported, ""},
		{"at midnight the day starts again", atHome("grace").Input(item("one", "bikes", day(1)), day(1)), ""},
	})
}

func TestQuotaCountsAKeyNewToItsNetworkAtItsFirstItem(t *testing.T) {
	over := "rate-limited: too many new keys from this network today [quota.network retry=43200]"
	r := newRelay(t, newQuota(t, quota.QuotaConfig{Kinds: counted, NewKeysPerNetworkPerDay: atMost(1)}))
	carol, dave, erin := atHome("carol"), atHome("dave"), atHome("erin")
	r.facts.Seen = map[string]time.Time{erin.Signer.PublicKey(): noon.Add(-30 * 24 * time.Hour)}
	profile := func(s policytest.Sender) policy.Input {
		return s.Input(nostr.Event{CreatedAt: noon.Unix(), Kind: 0, Content: "{}"}, noon)
	}
	r.play(t, []step{
		{"carol's profile, of a kind the quota doesn't count", profile(carol), ""},
		{"then her first item, from home", carol.Input(item("one", "bikes", noon), noon), ""},
		{"dave's profile", profile(dave), ""},
		{"then his first item, over home's cap", dave.Input(item("one", "bikes", noon), noon), over},
		{"the first item of a key the relay took events by a month ago", erin.Input(item("one", "bikes", noon), noon),
			over},
		{"carol's next: her key isn't new to the quota any more", carol.Input(item("two", "bikes", noon), noon), ""},
	})
}
