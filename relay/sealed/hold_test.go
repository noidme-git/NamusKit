package sealed_test

import (
	"errors"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/sealed"
)

// forHold is the reason the tests hold by.
const forHold = "order:2026-121"

func TestAHeldObjectSurvivesItsSweep(t *testing.T) {
	// Proofs are kept 30 days. Each test holds one, sweeps at day 30, and sweeps again at the hold's end.
	tests := []struct {
		name     string
		kind     string
		holdTill time.Duration
		reopen   bool
		survives bool
	}{
		{"a hold past the retention", proof, 200 * day, false, true},
		{"a hold past the retention, after Open again", proof, 200 * day, true, true},
		{"a record held past its retention", registration, 400 * day, false, true},
		{"a hold that ends before the retention", proof, 10 * day, false, false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			f := newFixture(t)
			_, public := evidenceKey(t)
			o := withRecords(f.options(), public)
			store := open(t, o)
			ref := put(t, store, test.kind, []byte("what an order needs kept"))
			if err := store.Hold(ref, start.Add(test.holdTill), moderator, forHold); err != nil {
				t.Fatalf("Hold: %v", err)
			}
			if test.reopen {
				store.Close()
				store = open(t, o)
			}
			retention := 30 * day
			if test.kind == registration {
				retention = 180 * day
			}
			f.clock.Advance(retention)
			swept, err := store.Sweep()
			if err != nil || (len(swept) == 0) != test.survives {
				t.Fatalf("Sweep at the retention date = %v, %v; want it to survive: %v", swept, err, test.survives)
			}
			if !test.survives {
				return
			}
			f.clock.Advance(test.holdTill - retention - time.Second)
			if swept, err := store.Sweep(); err != nil || len(swept) != 0 {
				t.Fatalf("Sweep a second before the hold ends = %v, %v; want none", swept, err)
			}
			f.clock.Advance(time.Second)
			if swept, err := store.Sweep(); err != nil || len(swept) != 1 || swept[0] != ref {
				t.Errorf("Sweep as the hold ends = %v, %v; want %v", swept, err, ref)
			}
		})
	}
}

func TestHoldRefuses(t *testing.T) {
	f := newFixture(t)
	store := open(t, f.options())
	ref := put(t, store, proof, []byte("a photo's bytes"))
	shredded := put(t, store, proof, []byte("another photo's bytes"))
	f.clock.Advance(30 * day)
	if err := store.Hold(ref, start.Add(60*day), moderator, forHold); err != nil {
		t.Fatal(err)
	}
	if _, err := store.Sweep(); err != nil {
		t.Fatal(err)
	}
	tests := []struct {
		name  string
		ref   sealed.Ref
		until time.Time
		want  error
	}{
		{"a hold that ends at the store's time", ref, f.clock.Now(), sealed.ErrHold},
		{"a hold that ended before it", ref, start, sealed.ErrHold},
		{"a shredded object", shredded, start.Add(90 * day), sealed.ErrShredded},
		{"no object", sealed.Ref("00000000000000000000000000000000"), start.Add(90 * day), sealed.ErrNotFound},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if err := store.Hold(test.ref, test.until, moderator, forHold); !errors.Is(err, test.want) {
				t.Errorf("Hold: %v; want %v", err, test.want)
			}
		})
	}
}
