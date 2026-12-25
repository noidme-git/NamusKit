package quota_test

import (
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/chain"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
	"github.com/noidme-git/NamusKit/relay/policy/quota"
)

// A held event's review ends as a moderator decides: an approved event is imported byte for byte, and the relay's
// write policy lets it pass whether or not the import runs the policy; a rejected one is banned by its ID, and refused
// from then on, never held for review again.

// rejected is a Hold's answer to an event a moderator rejected in review, in its default words.
const rejected = "blocked: rejected in review [hold.rejected]"

// rejectionWhy is the why a moderator's rejection in review bans an event with, for the tests' holds, whose ID is
// "hold": the rule of the hold's refusal.
const rejectionWhy = "hold.rejected"

// reject rejects in, an event the relay holds, as a moderator does at at: the facts forget it, and the ban list bans
// it by its ID, as an event rejected in review.
func (r *relay) reject(t *testing.T, in policy.Input, at time.Time) {
	t.Helper()
	if _, isHeld := r.facts.Holds[in.Event.ID]; !isHeld {
		t.Fatal("rejecting an event the relay doesn't hold")
	}
	delete(r.facts.Holds, in.Event.ID)
	r.facts.BanList = banList(t, append(r.facts.Bans().Entries(), bans.Entry{Subject: bans.Event,
		Value: in.Event.ID, Why: rejectionWhy, Ticket: "T-1", At: at})...)
}

// banList is the ban list a file of entries gives.
func banList(t *testing.T, entries ...bans.Entry) *bans.List {
	t.Helper()
	lines, err := bans.Parse(nil).Append(entries...)
	if err != nil {
		t.Fatalf("Append: %v", err)
	}
	return bans.Parse(lines)
}

// resent is in, sent again by its sender, byte for byte, and decided at now.
func resent(in policy.Input, now time.Time) policy.Input {
	in.Received, in.Now = now, now
	return in
}

func TestARejectedEventIsRefusedNeverHeldAgain(t *testing.T) {
	young := quota.HoldWhen{NewKey: &quota.NewKeyHold{YoungerThan: days(7)}}
	r := newRelay(t, newHold(t, quota.HoldConfig{Kinds: counted, When: young}))
	one := alice.Input(item("one", "bikes", noon), noon)
	r.play(t, []step{{"a new key's item", one, heldNew}})
	r.reject(t, one, noon.Add(time.Hour))
	later, aged := noon.Add(2*time.Hour), noon.Add(8*24*time.Hour)
	carols := policytest.NewSender("carol").Input(nostr.Event{CreatedAt: noon.Unix(), Kind: 1, Content: "a note"},
		noon)
	r.facts.BanList = banList(t, append(r.facts.Bans().Entries(), bans.Entry{Subject: bans.Event,
		Value: carols.Event.ID, Why: "spam.repeat", Ticket: "T-2", At: noon.Add(time.Hour)})...)
	r.play(t, []step{
		{"sent again while its key is new", resent(one, later), rejected},
		{"another of the key's items, which no one rejected", alice.Input(item("two", "bikes", later), later),
			heldNew},
		{"a banned event of a kind the hold doesn't hold, which is the bans rule's to refuse", resent(carols, later),
			""},
		{"sent again once its key is old, which the hold wouldn't hold", resent(one, aged), rejected},
	})
	if len(r.facts.Holds) != 1 {
		t.Errorf("holding %d events, want the item no one rejected alone", len(r.facts.Holds))
	}

	r.facts.BanList = banList(t, append(r.facts.Bans().Entries(), bans.Entry{Subject: bans.Event,
		Value: one.Event.ID, Lift: true, Why: "appeal.upheld", Ticket: "T-1", At: aged})...)
	r.play(t, []step{{"once its rejection is lifted, decided as any other: its key is old, so it's taken",
		resent(one, aged.Add(time.Second)), ""}})

	t.Run("in the hold's words, and without rule references", func(t *testing.T) {
		h := newHold(t, quota.HoldConfig{Kinds: counted, When: young,
			Words: quota.HoldWords{Rejected: "turned down by a moderator"}})
		r := newRelay(t, h)
		r.play(t, []step{{"a new key's item", one, heldNew}})
		r.reject(t, one, noon.Add(time.Hour))
		r.play(t, []step{{"sent again", resent(one, later), "blocked: turned down by a moderator [hold.rejected]"}})
		plain, err := chain.New([]policy.Rule{newHold(t, quota.HoldConfig{Kinds: counted, When: young})},
			chain.Options{})
		if err != nil {
			t.Fatalf("chain.New: %v", err)
		}
		r.chain = plain
		r.play(t, []step{{"sent again, to a profile with no rule references", resent(one, later),
			"blocked: rejected in review"}})
	})
}

func TestAnApprovedEventPassesItsHold(t *testing.T) {
	h := newHold(t, quota.HoldConfig{Kinds: counted, When: quota.HoldWhen{NewKey: &quota.NewKeyHold{
		YoungerThan: days(7)}}})
	r := newRelay(t, h)
	one, two := alice.Input(item("one", "bikes", noon), noon), alice.Input(item("two", "bikes", noon), noon)
	r.play(t, []step{{"a new key's item", one, heldNew}, {"and its next", two, heldNew}})
	for _, approved := range []policy.Input{one, two} {
		held := r.facts.Holds[approved.Event.ID]
		held.Approved = true
		r.facts.Holds[approved.Event.ID] = held
	}

	again, err := chain.New([]policy.Rule{h, refuser{d: "two"}}, chain.Options{RuleRefs: true})
	if err != nil {
		t.Fatalf("chain.New: %v", err)
	}
	r.chain = again
	later := noon.Add(time.Hour)
	r.play(t, []step{
		{"approved and imported while its key is new, which the hold would hold", imported(one, later), ""},
		{"approved, and refused by a rule the profile added since", imported(two, later),
			"blocked: refused [refuser]"},
		{"another of the key's items, which no one approved", alice.Input(item("three", "bikes", later), later),
			heldNew},
	})
	if len(r.facts.Accepted) != 1 || string(r.facts.Accepted[0].Raw) != string(one.Raw) {
		t.Errorf("accepted %d events, want the approved one alone, its bytes as they came", len(r.facts.Accepted))
	}
	if _, kept := r.facts.Holds[one.Event.ID]; kept {
		t.Error("the approved event, accepted, is still held")
	}
	if !r.facts.Approved(two.Event.ID) {
		t.Error("the refused import took the approval, which the next import needs")
	}
}

// banned is a stand-in for the bans rule, which another package owns: it refuses, blocked, each event the ban list
// bans, naming the entry's subject.
type banned struct{}

// ID names the rule in its chain.
func (banned) ID() string {
	return "bans"
}

// Check refuses an event the ban list in f bans at in.Now.
func (banned) Check(in policy.Input, f policy.Facts) (policy.Verdict, bool) {
	entry, isBanned := f.Bans().MatchEvent(in.Event, in.Now)
	if !isBanned {
		return policy.Verdict{}, false
	}
	return policy.Verdict{Action: policy.Reject, Reason: nostr.Reason{Code: nostr.CodeBlocked,
		Words: "banned by the relay's moderators", Rule: "bans." + string(entry.Subject)}}, true
}

func TestATakedownIsTheBansRulesToAnswer(t *testing.T) {
	r := newRelay(t, newHold(t, newKeysHeld), banned{}) // the hold first, so its answer would come first
	r.facts.Seen = map[string]time.Time{bob.Signer.PublicKey(): noon.Add(-30 * 24 * time.Hour)}
	live := bob.Input(item("one", "bikes", noon), noon)
	r.play(t, []step{{"an old key's item, live", live, ""}})
	at := noon.Add(time.Hour)
	r.facts.BanList = banList(t,
		bans.Entry{Subject: bans.Event, Value: live.Event.ID, Why: "prohibited", Ticket: "T-9", At: at},
		bans.Entry{Subject: bans.Address, Value: addressOf(bob, "one").String(), Why: "prohibited", Ticket: "T-9",
			At: at})
	r.play(t, []step{{"taken down, and sent again: banned, not rejected in review", resent(live, at.Add(time.Hour)),
		"blocked: banned by the relay's moderators [bans.address]"}})
}
