package quota_test

import (
	"errors"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
	"github.com/noidme-git/NamusKit/relay/policy/quota"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// The answers a Hold's chain gives: every hold in the default words for holds, with its why.
const (
	heldNew  = "restricted: held for review [hold.new-key]"
	heldArea = "restricted: held for review [hold.area]"
)

// newHold makes the Hold c configures, failing the test when it's refused.
func newHold(t *testing.T, c quota.HoldConfig) *quota.Hold {
	t.Helper()
	h, err := quota.NewHold(c)
	if err != nil {
		t.Fatalf("NewHold: %v", err)
	}
	return h
}

// in is an area tag naming cell (a g tag).
func in(cell string) []string {
	return []string{"g", cell}
}

// approve approves in, an event the relay holds, as a moderator does: the facts keep it approved, and the relay
// imports its bytes through the chain, which must accept it.
func (r *relay) approve(t *testing.T, in policy.Input) {
	t.Helper()
	held, isHeld := r.facts.Holds[in.Event.ID]
	if !isHeld {
		t.Fatal("approving an event the relay doesn't hold")
	}
	held.Approved = true
	r.facts.Holds[in.Event.ID] = held
	if got := r.send(imported(in, in.Now)); got != "" {
		t.Errorf("the approved event, imported: got %q, want it accepted", got)
	}
}

// imported is in as the relay's import brings it back at now: the same bytes, from no client's network.
func imported(in policy.Input, now time.Time) policy.Input {
	in.Source, in.Received, in.Now = policy.Source{Type: policy.SourceImport}, now, now
	return in
}

func TestHoldHoldsANewKeysEvents(t *testing.T) {
	r := newRelay(t, newHold(t, quota.HoldConfig{Kinds: counted,
		When: quota.HoldWhen{NewKey: &quota.NewKeyHold{YoungerThan: days(7)}}}))
	r.facts.Seen = map[string]time.Time{bob.Signer.PublicKey(): noon.Add(-8 * 24 * time.Hour)}
	weekOld := noon.Add(7 * 24 * time.Hour)
	r.play(t, []step{
		{"a key the relay never saw is new", alice.Input(item("one", "bikes", noon), noon), heldNew},
		{"a key first seen eight days ago isn't", bob.Input(item("one", "bikes", noon), noon), ""},
		{"the new key a second before it's a week old", alice.Input(item("two", "bikes", weekOld.Add(-time.Second)),
			weekOld.Add(-time.Second)), heldNew},
		{"and once it is", alice.Input(item("three", "bikes", weekOld), weekOld), ""},
		{"an event of a kind the hold doesn't hold", policytest.NewSender("carol").Input(nostr.Event{
			CreatedAt: noon.Unix(), Kind: 1, Content: "a note"}, noon), ""},
	})
}

func TestHoldHoldsAKeysFirstEvents(t *testing.T) {
	r := newRelay(t, newHold(t, quota.HoldConfig{Kinds: counted,
		When: quota.HoldWhen{NewKey: &quota.NewKeyHold{First: atMost(2)}}}))
	r.facts.Seen = map[string]time.Time{bob.Signer.PublicKey(): noon.Add(-8 * 24 * time.Hour)}
	one, two := alice.Input(item("one", "bikes", noon), noon), alice.Input(item("two", "bikes", noon), noon)
	r.play(t, []step{
		{"a key's first event", one, heldNew},
		{"an old key's first, as every key's are", bob.Input(item("one", "bikes", noon), noon), heldNew},
	})
	r.approve(t, one)
	r.play(t, []step{{"its second, once its first passed", two, heldNew}})
	r.approve(t, two)
	r.play(t, []step{
		{"its third, once two passed", alice.Input(item("three", "bikes", noon), noon), ""},
		{"and every one after", alice.Input(item("four", "bikes", noon), noon), ""},
		{"another key's are its own", bob.Input(item("two", "bikes", noon), noon), heldNew},
	})

	t.Run("with an age too", func(t *testing.T) {
		r := newRelay(t, newHold(t, quota.HoldConfig{Kinds: counted,
			When: quota.HoldWhen{NewKey: &quota.NewKeyHold{YoungerThan: days(7), First: atMost(1)}}}))
		first := alice.Input(item("one", "bikes", noon), noon)
		r.play(t, []step{{"a new key's first event", first, heldNew}})
		r.approve(t, first)
		later := noon.Add(7 * 24 * time.Hour)
		r.play(t, []step{
			{"its second, while it's new", alice.Input(item("two", "bikes", noon), noon), heldNew},
			{"once it's a week old", alice.Input(item("two", "bikes", later), later), ""},
		})
	})
}

func TestHoldHoldsAnAreasEventsUntilItEnds(t *testing.T) {
	ends := noon.Add(time.Hour)
	r := newRelay(t, newHold(t, quota.HoldConfig{Kinds: counted, When: quota.HoldWhen{Areas: []quota.AreaHold{
		{Cell: "tdr1", Until: &ends, YoungerThan: days(7)}, {Cell: "u4pr", Until: &ends}}}}))
	r.facts.Seen = map[string]time.Time{bob.Signer.PublicKey(): noon.Add(-8 * 24 * time.Hour)}
	r.play(t, []step{
		{"a new key's item in the area", alice.Input(item("one", "bikes", noon, in("tdr"), in("tdr1"),
			in("tdr1w")), noon), heldArea},
		{"in a cell inside it", alice.Input(item("two", "bikes", noon, in("tdr1wx")), noon), heldArea},
		{"in a cell around it, which isn't in it", alice.Input(item("three", "bikes", noon, in("tdr")), noon), ""},
		{"in another area", alice.Input(item("four", "bikes", noon, in("tdq")), noon), ""},
		{"an old key's, which an area of new keys doesn't hold", bob.Input(item("one", "bikes", noon, in("tdr1")),
			noon), ""},
		{"which an area of every key does", bob.Input(item("two", "bikes", noon, in("u4pr")), noon), heldArea},
		{"a second before the hold ends", alice.Input(item("five", "bikes", ends.Add(-time.Second), in("tdr1")),
			ends.Add(-time.Second)), heldArea},
		{"as it ends", alice.Input(item("six", "bikes", ends, in("tdr1")), ends), ""},
	})
}

func TestNewHoldRefusesWhatItCantRun(t *testing.T) {
	ends, none := noon, config.Duration(0)
	tests := []struct {
		name   string
		config quota.HoldConfig
		want   strict.Errors
	}{
		{"nothing", quota.HoldConfig{}, strict.Errors{{Path: "$.kinds", Problem: quota.NoKinds},
			{Path: "$.when", Problem: quota.NoTriggers}}},
		{"a new key's hold with neither an age nor a first", quota.HoldConfig{Kinds: counted,
			When: quota.HoldWhen{NewKey: &quota.NewKeyHold{}}},
			strict.Errors{{Path: "$.when.newKey", Problem: quota.NoNewKeyTrigger}}},
		{"a new key's hold with an age of nothing and a first of none", quota.HoldConfig{Kinds: counted,
			When: quota.HoldWhen{NewKey: &quota.NewKeyHold{YoungerThan: &none, First: atMost(0)}}},
			strict.Errors{{Path: "$.when.newKey.youngerThan", Problem: quota.BadAge},
				{Path: "$.when.newKey.first", Problem: quota.BadFirst}}},
		{"an area with no cell, no end and an age of nothing", quota.HoldConfig{Kinds: counted,
			When: quota.HoldWhen{Areas: []quota.AreaHold{{Cell: "tdr1", Until: &ends},
				{YoungerThan: &none}}}},
			strict.Errors{{Path: "$.when.areas[1].cell", Problem: quota.NoCell},
				{Path: "$.when.areas[1].youngerThan", Problem: quota.BadAge},
				{Path: "$.when.areas[1].until", Problem: quota.NoEnd}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			h, err := quota.NewHold(test.config)
			if got, _ := errors.AsType[strict.Errors](err); h != nil || !slices.Equal(got, test.want) {
				t.Errorf("got %v (a hold: %v), want %v", err, h != nil, test.want)
			}
		})
	}
}
