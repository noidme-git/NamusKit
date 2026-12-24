package access_test

import (
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

func TestRegisterAddsTheFourRules(t *testing.T) {
	// A profile of all four, in the order a spam table runs them: each refusal comes before the rate, so a refused
	// event spends no token.
	c := chainOf(t, keyLists,
		step{"bans", `{}`},
		step{"authors", `{"authors":[{"kinds":[1985],"allow":"@moderators"}]}`},
		step{"pow", `{"floors":[{"kinds":[1],"minBits":8}]}`},
		step{"rate", `{"network":{"burst":1,"perSecond":1}}`})
	facts := factsBanning(t, banned(bans.Key, bob))
	unworked := strings.Repeat("f", 64)
	tests := []struct {
		name string
		ev   nostr.Event
		want string
	}{
		{"a banned key's note", by(bob, event(noteKind, sixteenBits)),
			"blocked: banned by the relay's moderators [bans.key]"},
		{"a label from a key that doesn't moderate", by(carol, event(labelKind, sixteenBits)),
			"restricted: only some authors may write this kind [authors.allow]"},
		{"a note without work", event(noteKind, unworked), "pow: proof of work below 8 bits [pow]"},
		{"a note with work, which takes the network's one token", event(noteKind, sixteenBits), ""},
		{"the next note, past the burst", event(noteKind, sixteenBits),
			"rate-limited: too many events, try again later [rate.network retry=1]"},
	}
	for _, test := range tests {
		if got := answer(c, input(test.ev, "network:a", noon), facts); got != test.want {
			t.Errorf("%s: got %q, want %q", test.name, got, test.want)
		}
	}
}
