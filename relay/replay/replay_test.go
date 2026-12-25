package replay_test

import (
	"sync"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/replay"
)

// start is when the tests below begin.
var start = time.Unix(1_800_000_000, 0)

// step is one Take of a test: at, past start, the memory takes key until expires, past start, and reports want.
type step struct {
	at      time.Duration
	key     string
	expires time.Duration
	want    bool
}

// takeEach runs steps on memory in order.
func takeEach(t *testing.T, memory *replay.Memory[string], steps []step) {
	t.Helper()
	for index, s := range steps {
		if got := memory.Take(s.key, start.Add(s.expires), start.Add(s.at)); got != s.want {
			t.Errorf("step %d, %q at %v: Take = %t, want %t", index, s.key, s.at, got, s.want)
		}
	}
}

// A key is taken once: until it expires, the memory holds it and refuses it again; from the time it expires, it holds
// it no more, and takes it again.
func TestAKeyIsTakenOnceUntilItExpires(t *testing.T) {
	memory := replay.New[string](4)
	takeEach(t, memory, []step{
		{0, "credential", time.Minute, true},
		{0, "credential", time.Minute, false},
		{time.Minute - time.Second, "credential", 2 * time.Minute, false},
	})
	holds := []struct {
		at   time.Duration
		want bool
	}{
		{0, true},
		{time.Minute - time.Second, true},
		{time.Minute, false},
	}
	for _, h := range holds {
		if got := memory.Has("credential", start.Add(h.at)); got != h.want {
			t.Errorf("Has at %v = %t, want %t", h.at, got, h.want)
		}
	}
	takeEach(t, memory, []step{{time.Minute, "credential", 2 * time.Minute, true}})
	if memory.Has("another", start) {
		t.Error("Has holds a key never taken")
	}
}

// The memory holds at most its bound. Full of keys that haven't expired, it still takes a new one, and forgets the
// one that expires soonest, whenever it was taken, so no one waits on room; each frees its room once it expires.
func TestAFullMemoryForgetsTheKeyThatExpiresSoonest(t *testing.T) {
	// The first taken expires last, so forgetting the soonest to expire differs from forgetting the oldest.
	takeEach(t, replay.New[string](2), []step{
		{0, "long", 300 * time.Second, true},
		{0, "short", 60 * time.Second, true},
		{0, "middle", 120 * time.Second, true}, // full: it forgets the short one, the soonest to expire
		{0, "long", 300 * time.Second, false},
		{0, "middle", 120 * time.Second, false},
		{0, "short", 60 * time.Second, true}, // forgotten, it's taken again, and the middle one, now the soonest, goes
		{0, "long", 300 * time.Second, false},
		{60 * time.Second, "fourth", 300 * time.Second, true}, // the short one has expired: its room is free
		{60 * time.Second, "long", 300 * time.Second, false},
		{60 * time.Second, "fourth", 300 * time.Second, false},
	})
}

// A bound below one holds one key, so the memory still refuses the key it took last.
func TestABoundBelowOneHoldsOne(t *testing.T) {
	for _, most := range []int{0, -1} {
		takeEach(t, replay.New[string](most), []step{
			{0, "first", time.Minute, true},
			{0, "first", time.Minute, false},
			{0, "second", time.Minute, true},
			{0, "second", time.Minute, false},
			{0, "first", time.Minute, true},
		})
	}
}

// A key may be any comparable value, such as an authorization's ID with the blob it was taken for: each pair is
// taken once.
func TestAKeyIsAnyComparableValue(t *testing.T) {
	type use struct{ id, blob string }
	memory := replay.New[use](4)
	expires := start.Add(time.Minute)
	for index, s := range []struct {
		key  use
		want bool
	}{
		{use{"authorization", "photo"}, true},
		{use{"authorization", "another photo"}, true},
		{use{"authorization", "photo"}, false},
	} {
		if got := memory.Take(s.key, expires, start); got != s.want {
			t.Errorf("step %d: Take(%v) = %t, want %t", index, s.key, got, s.want)
		}
	}
}

// Of several takes of one key at once, one passes.
func TestOneOfConcurrentTakesPasses(t *testing.T) {
	memory := replay.New[string](4)
	const takes = 8
	results := make(chan bool, takes)
	var started sync.WaitGroup
	for range takes {
		started.Go(func() { results <- memory.Take("credential", start.Add(time.Minute), start) })
	}
	started.Wait()
	close(results)
	passed := 0
	for took := range results {
		if took {
			passed++
		}
	}
	if passed != 1 {
		t.Errorf("%d of %d takes passed, want 1", passed, takes)
	}
}
