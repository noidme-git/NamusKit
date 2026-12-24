package bloblife_test

import (
	"errors"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/contract"
)

// day is a day.
const day = 24 * time.Hour

// retaining is a namespace's options with the retention clocks given, and no classifier.
func retaining(orphanAfter, unusedAfter, lifetime time.Duration) bloblife.Options {
	options := sealedOptions()
	options.Policy.OrphanAfter, options.Policy.UnusedAfter, options.Policy.Lifetime = orphanAfter, unusedAfter, lifetime
	return options
}

// TestEachClockDeletesABlobAtItsTime: a blob no live event has ever named is deleted, as orphaned, at orphanAfter
// after its last upload, as each upload of it, by a new owner or one again, gives its uploader orphanAfter to name
// it; one named, then named no more, as unused, at unusedAfter after it was last named or last uploaded, so an
// upload never brings its deletion sooner; and any blob, as expired, at its lifetime after it was first stored,
// however it's named. A clock the policy doesn't give deletes nothing.
func TestEachClockDeletesABlobAtItsTime(t *testing.T) {
	type step struct {
		at         time.Duration // after start
		referenced bool          // a live event names the blob at this time
		uploader   string        // a key that uploads the blob at this time; empty for none
		want       bloblife.Removal
	}
	tests := []struct {
		name    string
		options bloblife.Options
		steps   []step
	}{
		{"never named", retaining(2*day, 30*day, 0), []step{
			{2*day - time.Second, false, "", ""}, {2 * day, false, "", bloblife.Orphaned}}},
		{"named once", retaining(2*day, 30*day, 0), []step{
			{time.Hour, true, "", ""}, {2 * day, false, "", ""},
			{time.Hour + 30*day - time.Second, false, "", ""}, {time.Hour + 30*day, false, "", bloblife.Unused}}},
		{"named again, which starts the unused clock again", retaining(2*day, 30*day, 0), []step{
			{time.Hour, true, "", ""}, {20 * day, true, "", ""},
			{20*day + 30*day - time.Second, false, "", ""}, {50 * day, false, "", bloblife.Unused}}},
		{"another owner's upload just before the orphan clock", retaining(2*day, 30*day, 0), []step{
			{2*day - time.Minute, false, alice, ""}, {2 * day, false, "", ""},
			{4*day - time.Minute - time.Second, false, "", ""}, {4*day - time.Minute, false, "", bloblife.Orphaned}}},
		{"the same owner's upload again just before the orphan clock", retaining(2*day, 30*day, 0), []step{
			{2*day - time.Minute, false, bob, ""}, {2 * day, false, "", ""},
			{4*day - time.Minute - time.Second, false, "", ""}, {4*day - time.Minute, false, "", bloblife.Orphaned}}},
		{"a name after an upload, which stops its orphan clock", retaining(2*day, 30*day, 0), []step{
			{day, false, alice, ""}, {day + time.Hour, true, "", ""}, {3*day + time.Hour, false, "", ""},
			{day + time.Hour + 30*day - time.Second, false, "", ""},
			{day + time.Hour + 30*day, false, "", bloblife.Unused}}},
		{"an upload just before the unused clock", retaining(0, 30*day, 0), []step{
			{time.Hour, true, "", ""}, {time.Hour + 30*day - time.Minute, false, alice, ""},
			{time.Hour + 30*day, false, "", ""}, {time.Hour + 60*day - time.Minute - time.Second, false, "", ""},
			{time.Hour + 60*day - time.Minute, false, "", bloblife.Unused}}},
		{"an upload of a blob named no more, which starts its unused clock again, not the orphan clock",
			retaining(2*day, 30*day, 0), []step{
				{time.Hour, true, "", ""}, {time.Hour + 30*day - time.Minute, false, alice, ""},
				{time.Hour + 30*day, false, "", ""}, {time.Hour + 32*day - time.Minute, false, "", ""},
				{time.Hour + 60*day - time.Minute - time.Second, false, "", ""},
				{time.Hour + 60*day - time.Minute, false, "", bloblife.Unused}}},
		{"an early upload of a blob named no more, which brings its deletion no sooner", retaining(2*day, 30*day, 0),
			[]step{{time.Hour, true, "", ""}, {day, false, alice, ""}, {3 * day, false, "", ""},
				{day + 30*day - time.Second, false, "", ""}, {day + 30*day, false, "", bloblife.Unused}}},
		{"an upload of a named blob where only the orphan clock runs, which starts none", retaining(2*day, 0, 0),
			[]step{{time.Hour, true, "", ""}, {day, false, alice, ""}, {3650 * day, false, "", ""}}},
		{"an upload where only the unused clock runs, which starts none", retaining(0, 30*day, 0), []step{
			{day, false, alice, ""}, {3650 * day, false, "", ""}}},
		{"a lifetime, named or not", retaining(0, 0, 2*day), []step{
			{time.Hour, true, "", ""}, {2*day - time.Second, true, "", ""}, {2 * day, true, "", bloblife.Expired}}},
		{"a lifetime, from the first upload", retaining(0, 0, 2*day), []step{
			{2*day - time.Minute, false, alice, ""}, {2 * day, false, "", bloblife.Expired}}},
		{"a lifetime before the orphan clock", retaining(3*day, 0, 2*day), []step{
			{2 * day, false, "", bloblife.Expired}}},
		{"no clock", sealedOptions(), []step{{3650 * day, false, "", ""}}},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			life, clock := lifecycle(t, tc.options)
			record := upload(t, life, bob, sealed, bloblife.Record{})
			for _, s := range tc.steps {
				clock.Advance(start.Add(s.at).Sub(clock.Now()))
				if s.uploader != "" {
					record = upload(t, life, s.uploader, sealed, record)
				}
				if s.referenced {
					record = life.Reference(record)
				}
				if got := life.Retain(record).Removal; got != s.want {
					t.Fatalf("at %v: removal %q; want %q", s.at, got, s.want)
				}
			}
		})
	}
}

// TestNoClockDeletesAHeldBlob: a blob a ticket holds, or a quarantined one, is kept past every clock; released by
// its last ticket, it goes at the next decision.
func TestNoClockDeletesAHeldBlob(t *testing.T) {
	life, clock := lifecycle(t, retaining(2*day, 30*day, 2*day))
	stored := upload(t, life, bob, sealed, bloblife.Record{})
	held, err := life.Hold(stored, "T-7")
	if err != nil {
		t.Fatalf("Hold: %v", err)
	}
	held, err = life.Hold(held, "T-3")
	if err != nil {
		t.Fatalf("Hold: %v", err)
	}
	if again, _ := life.Hold(held, "T-7"); !slices.Equal(again.Holds, []string{"T-3", "T-7"}) || !held.IsHeld() {
		t.Fatalf("holds %v; want each ticket once, in order", again.Holds)
	}
	if stored.IsHeld() || len(stored.Holds) != 0 {
		t.Fatalf("Hold changed the record it was given: %+v", stored)
	}
	clock.Advance(365 * day)
	if got := life.Retain(held).Removal; got != "" {
		t.Fatalf("a held blob: removal %q; want it kept", got)
	}
	held = life.Release(held, "T-7")
	if got := life.Retain(held).Removal; got != "" || !held.IsHeld() {
		t.Fatalf("a blob one ticket still holds: removal %q; want it kept", got)
	}
	released := life.Release(held, "T-3")
	if got := life.Retain(released).Removal; got != bloblife.Expired || released.IsHeld() {
		t.Fatalf("a blob no ticket holds: removal %q, held %t; want %q", got, released.IsHeld(), bloblife.Expired)
	}

	options := retaining(2*day, 0, 0)
	options.Classifier = answers(contract.SafetyVerdict{State: contract.SafetyFlagged})
	options.Policy.DefaultClass = "review"
	life, clock = lifecycle(t, options)
	flagged, _ := check(life, upload(t, life, bob, photo, bloblife.Record{}))
	clock.Advance(3 * day)
	if got := life.Retain(flagged).Removal; got != "" || !flagged.IsHeld() {
		t.Fatalf("a quarantined blob: removal %q, held %t; want it kept, held", got, flagged.IsHeld())
	}
}

// TestAHoldNamesATicket: a hold names its ticket as the ban list does, so one that isn't a ticket's name is refused.
func TestAHoldNamesATicket(t *testing.T) {
	life, _ := lifecycle(t, sealedOptions())
	record := upload(t, life, bob, sealed, bloblife.Record{})
	for _, ticket := range []string{"", "T 1", "T-1\n", strings.Repeat("T", 65)} {
		if held, err := life.Hold(record, ticket); !errors.Is(err, bloblife.ErrInput) || held.IsHeld() {
			t.Fatalf("Hold(%q): %v, held %t; want %v", ticket, err, held.IsHeld(), bloblife.ErrInput)
		}
	}
}

// TestNewRefusesAClockBelowZero: a retention clock below zero is refused.
func TestNewRefusesAClockBelowZero(t *testing.T) {
	for _, options := range []bloblife.Options{retaining(-time.Second, 0, 0), retaining(0, -time.Second, 0),
		retaining(0, 0, -time.Second)} {
		options.Bans, options.Now = noBans, func() time.Time { return start }
		if life, err := bloblife.New(options); !errors.Is(err, bloblife.ErrOptions) || life != nil {
			t.Fatalf("New(%+v): %v; want %v", options.Policy, err, bloblife.ErrOptions)
		}
	}
}
