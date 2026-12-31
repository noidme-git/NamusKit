package replay

import (
	"testing"
	"time"
)

// This test reads what the memory holds from inside: a key that has expired reads as gone through Has, and a full
// memory forgets the soonest to expire, an expired one first, anyway. What Take frees once keys expire shows only
// here: what the memory holds shrinks back to the keys that haven't expired, though it has room to keep the rest.

// The memory forgets a key once it has expired, when it next takes one, though it has room to keep it.
func TestTheMemoryForgetsAKeyOnceItExpires(t *testing.T) {
	start := time.Unix(1_800_000_000, 0)
	memory := New[string](4) // room for every key below, so none is forgotten for want of room
	steps := []struct {
		name      string
		at        time.Duration // past start, when the memory takes key
		key       string
		expires   time.Duration // past start
		wantEarly bool          // whether the memory holds the early key after it
	}{
		{"the early one, for a minute", 0, "early", time.Minute, true},
		{"another, for five", 0, "late", 5 * time.Minute, true},
		{"another, a second before the early one expires", time.Minute - time.Second, "next", 5 * time.Minute, true},
		{"another, as the early one expires", time.Minute, "last", 5 * time.Minute, false},
	}
	for _, step := range steps {
		if !memory.Take(step.key, start.Add(step.expires), start.Add(step.at)) {
			t.Fatalf("%s: Take refused a key it never took", step.name)
		}
		if _, got := memory.expires["early"]; got != step.wantEarly {
			t.Errorf("%s: holds the early one: got %t, want %t", step.name, got, step.wantEarly)
		}
	}
	if len(memory.expires) != 3 || len(memory.queue) != 3 {
		t.Errorf("holds %d keys, %d in its queue, want the 3 that haven't expired", len(memory.expires),
			len(memory.queue))
	}
}
