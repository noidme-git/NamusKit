package blobauth

import (
	"testing"
	"time"
)

// These tests drive the replay memory at its own seam, has and remember. What it frees once authorizations expire
// shows only here: Check and Accept refuse an expired authorization before they ask the memory, and a full memory
// forgets the soonest to expire, an expired one first, anyway.

// The memory forgets a use once its authorization has expired, when it next remembers one, though it has room to
// keep it: so what it holds shrinks back to the uses that haven't expired.
func TestMemoryForgetsAUseOnceItsAuthorizationExpires(t *testing.T) {
	start := time.Unix(1700000000, 0)
	held := newMemory(4) // room for every use below, so none is forgotten for want of room
	early := use{id: "early", blob: "a"}
	steps := []struct {
		name      string
		at        time.Duration // past start, when the memory remembers u
		u         use
		expires   time.Duration // past start
		wantEarly bool          // whether the memory holds early after it
	}{
		{"the early one, for a minute", 0, early, time.Minute, true},
		{"another, for five", 0, use{id: "late", blob: "a"}, 5 * time.Minute, true},
		{"another, a second before the early one expires", time.Minute - time.Second, use{id: "next", blob: "a"},
			5 * time.Minute, true},
		{"another, as the early one expires", time.Minute, use{id: "last", blob: "a"}, 5 * time.Minute, false},
	}
	for _, step := range steps {
		if err := held.remember(step.u, start.Add(step.expires), start.Add(step.at)); err != nil {
			t.Fatalf("%s: remember: %v", step.name, err)
		}
		if !held.has(step.u) {
			t.Errorf("%s: doesn't hold the use it remembered", step.name)
		}
		if got := held.has(early); got != step.wantEarly {
			t.Errorf("%s: holds the early one: got %t, want %t", step.name, got, step.wantEarly)
		}
	}
	for _, kept := range []use{{id: "late", blob: "a"}, {id: "next", blob: "a"}} {
		if !held.has(kept) {
			t.Errorf("forgot %q, which hasn't expired", kept.id)
		}
	}
}
