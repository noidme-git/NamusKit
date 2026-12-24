package quota_test

import (
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
	"github.com/noidme-git/NamusKit/relay/policy/quota"
)

// deletion is a deletion (NIP-09) of addresses, made at made.
func deletion(made time.Time, addresses ...nostr.Address) nostr.Event {
	tags := [][]string{{"k", "30402"}}
	for _, a := range addresses {
		tags = append(tags, []string{"a", a.String()})
	}
	return nostr.Event{CreatedAt: made.Unix(), Kind: 5, Tags: tags, Content: ""}
}

// takeDown records what a moderator's takedown of sender's item at d records: its slot freed.
func takeDown(r *relay, sender policytest.Sender, d string) {
	a := addressOf(sender, d)
	kept, _ := r.facts.Address(a)
	kept.Freed = true
	r.facts.SetAddress(a, kept)
}

func TestQuotaSlotsAreFreed(t *testing.T) {
	week := noon.Add(7 * 24 * time.Hour)
	tests := []struct {
		name  string
		frees func(r *relay) // sends or records what frees alice's bike at "one", made at noon, a minute later
		want  string         // the answer to a new bike after it
	}{
		{"nothing frees it", func(*relay) {}, "blocked: too many live items in this category [quota.active]"},
		{"a sale", func(r *relay) {
			r.send(alice.Input(item("one", "bikes", noon.Add(time.Minute), status("sold")), noon.Add(time.Minute)))
		}, ""},
		{"closing it", func(r *relay) {
			r.send(alice.Input(item("one", "bikes", noon.Add(time.Minute), status("closed")), noon.Add(time.Minute)))
		}, ""},
		{"a deletion naming it", func(r *relay) {
			r.send(alice.Input(deletion(noon.Add(time.Minute), addressOf(alice, "one")), noon.Add(time.Minute)))
		}, ""},
		{"a deletion made in the same second as it, which deletes it", func(r *relay) {
			r.send(alice.Input(deletion(noon, addressOf(alice, "one")), noon.Add(time.Minute)))
		}, ""},
		{"a deletion made before it, which leaves it live, frees nothing", func(r *relay) {
			r.send(alice.Input(deletion(noon.Add(-time.Minute), addressOf(alice, "one")), noon.Add(time.Minute)))
		}, "blocked: too many live items in this category [quota.active]"},
		{"a deletion of another key's item frees nothing of hers", func(r *relay) {
			r.send(bob.Input(deletion(noon.Add(time.Minute), addressOf(alice, "one")), noon.Add(time.Minute)))
		}, "blocked: too many live items in this category [quota.active]"},
		{"a sold version made before it, which the relay drops, frees nothing", func(r *relay) {
			r.send(alice.Input(item("one", "bikes", noon.Add(-time.Minute), status("sold")), noon.Add(time.Minute)))
		}, "blocked: too many live items in this category [quota.active]"},
		{"a moderator's takedown", func(r *relay) { takeDown(r, alice, "one") }, ""},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			r := newRelay(t, newQuota(t, quota.QuotaConfig{Kinds: counted, ActivePerCategory: atMost(1)}))
			if got := r.send(alice.Input(item("one", "bikes", noon), noon)); got != "" {
				t.Fatalf("the first bike: got %q, want it accepted", got)
			}
			test.frees(r)
			later := noon.Add(2 * time.Minute)
			if got := r.send(alice.Input(item("two", "bikes", later), later)); got != test.want {
				t.Errorf("a new bike after it: got %q, want %q", got, test.want)
			}
		})
	}

	t.Run("its expiry", func(t *testing.T) {
		r := newRelay(t, newQuota(t, quota.QuotaConfig{Kinds: counted, ActivePerCategory: atMost(1)}))
		r.play(t, []step{
			{"a bike that lasts a week", alice.Input(item("one", "bikes", noon, expiring(week)), noon), ""},
			{"a second bike a second before it lapses",
				alice.Input(item("two", "bikes", week.Add(-time.Second)), week.Add(-time.Second)),
				"blocked: too many live items in this category [quota.active]"},
			{"a second bike as it lapses", alice.Input(item("two", "bikes", week), week), ""},
		})
	})

	t.Run("taken again by its owner", func(t *testing.T) {
		r := newRelay(t, newQuota(t, quota.QuotaConfig{Kinds: counted, ActivePerCategory: atMost(1)}))
		minute := func(n int) time.Time { return noon.Add(time.Duration(n) * time.Minute) }
		r.play(t, []step{
			{"a bike", alice.Input(item("one", "bikes", minute(0)), minute(0)), ""},
			{"sold", alice.Input(item("one", "bikes", minute(1), status("sold")), minute(1)), ""},
			{"a second bike in the freed slot", alice.Input(item("two", "bikes", minute(2)), minute(2)), ""},
			{"the sold bike for sale again takes a slot, which isn't free",
				alice.Input(item("one", "bikes", minute(3)), minute(3)),
				"blocked: too many live items in this category [quota.active]"},
			{"the second bike deleted", alice.Input(deletion(minute(4), addressOf(alice, "two")), minute(4)), ""},
			{"so the sold bike fits now", alice.Input(item("one", "bikes", minute(5)), minute(5)), ""},
			{"and the deleted one, made after its deletion, doesn't",
				alice.Input(item("two", "bikes", minute(6)), minute(6)),
				"blocked: too many live items in this category [quota.active]"},
		})
	})
}
