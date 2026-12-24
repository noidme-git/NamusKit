package budget_test

import (
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/gate/budget"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// wrap gives a gift wrap (NIP-59) whose author is the one-time key at index: each wrap has its own.
func wrap(index int) nostr.Event {
	return nostr.Event{Kind: 1059, PubKey: key(1000 + index)}
}

// A login writes at most Wraps.PerLogin gift wraps, paced by the key it logged in as, whatever one-time key each wrap
// is made by. The key paces them on every connection it logs in on; a connection logged in as several keys writes
// only while each can pay, and a refused wrap spends none of them; a connection logged in as no key pays nothing
// here, as the write policy decides whether it may write at all; and an event of another kind isn't a wrap.
func TestWrapsPerLogin(t *testing.T) {
	alice, bob := key(0), key(1)
	tooFast := func(retry time.Duration) budget.Decision {
		return budget.Decision{Refusal: budget.TooManyWraps, Retry: retry}
	}
	// Two at once, then one each 32 seconds: numbers a float holds exactly, so the waits are whole.
	b, clock := newBudget(t, budget.Limits{Wraps: budget.WriteLimit{Kinds: []nostr.Kind{1059, 21059},
		PerLogin: budget.Rate{Count: 2, Per: 64 * time.Second}}})
	phone, laptop := open(t, b, home), open(t, b, nextHome)
	steps := []struct {
		name       string
		advance    time.Duration
		connection *budget.Connection
		event      nostr.Event
		logins     []string
		want       budget.Decision
	}{
		{"alice's first", 0, phone, wrap(1), []string{alice}, budget.Decision{}},
		{"alice's second", 0, phone, wrap(2), []string{alice}, budget.Decision{}},
		{"alice's third", 0, phone, wrap(3), []string{alice}, tooFast(32 * time.Second)},
		{"alice's third, an ephemeral wrap", 0, phone, nostr.Event{Kind: 21059, PubKey: alice}, []string{alice},
			tooFast(32 * time.Second)},
		{"alice's third, from her laptop", 0, laptop, wrap(4), []string{alice}, tooFast(32 * time.Second)},
		{"bob's first, from the laptop", 0, laptop, wrap(5), []string{bob}, budget.Decision{}},
		{"alice and bob, on one connection", 0, phone, wrap(6), []string{alice, bob}, tooFast(32 * time.Second)},
		{"bob's second", 0, laptop, wrap(7), []string{bob}, budget.Decision{}},
		{"a note of alice's", 0, phone, nostr.Event{Kind: 1, PubKey: alice}, []string{alice}, budget.Decision{}},
		{"a wrap with no login", 0, phone, wrap(8), nil, budget.Decision{}},
		{"alice, eight seconds on", 8 * time.Second, phone, wrap(9), []string{alice}, tooFast(24 * time.Second)},
		{"alice, once one is back", 24 * time.Second, laptop, wrap(10), []string{alice}, budget.Decision{}},
		{"alice again", 0, phone, wrap(11), []string{alice, alice}, tooFast(32 * time.Second)},
	}
	for _, step := range steps {
		clock.Advance(step.advance)
		if got := step.connection.Write(step.event, step.logins, ""); got != step.want {
			t.Errorf("%s: Write = %+v, want %+v", step.name, got, step.want)
		}
	}

	t.Run("no rate", func(t *testing.T) {
		b, _ := newBudget(t, budget.Limits{Wraps: budget.WriteLimit{Kinds: []nostr.Kind{1059}}})
		connection := open(t, b, home)
		for index := range 100 {
			if got := connection.Write(wrap(index), []string{alice}, ""); got != (budget.Decision{}) {
				t.Fatalf("wrap %d: Write = %+v, want it to pass", index, got)
			}
		}
	})
}
