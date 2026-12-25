package access_test

import (
	"errors"
	"maps"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// spamTable is a profile of all four rules, in the order a spam table runs them: each refusal comes before the
// rate, so a refused event spends no token.
var spamTable = []step{
	{"bans", `{}`},
	{"authors", `{"authors":[{"kinds":[1985],"allow":"@moderators"}]}`},
	{"pow", `{"floors":[{"kinds":[1],"minBits":8}]}`},
	{"rate", `{"network":{"burst":1,"perSecond":1}}`},
}

func TestRegisterAddsTheFourRules(t *testing.T) {
	c := chainOf(t, keyLists, spamTable...)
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

func TestRegisterRefusesAMissingModeratorsListAtItsPath(t *testing.T) {
	// The relay's folder holds every list but the moderators', which the spam table's labels rule names.
	files := maps.Clone(keyLists)
	delete(files, "moderators")
	_, err := build(true, files, spamTable...)
	want := strict.Errors{{Path: "$.rules[1].options.authors[0].allow", Problem: profile.UnknownReference}}
	if got, _ := errors.AsType[strict.Errors](err); !slices.Equal(got, want) {
		t.Errorf("got %v, want %v", err, want)
	}
}
