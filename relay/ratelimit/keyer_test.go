package ratelimit_test

import (
	"fmt"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/ratelimit"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// newKeyer makes a keyer whose salt is the seed's bytes, failing the test when it can't.
func newKeyer(t *testing.T, seed string) ratelimit.Keyer {
	t.Helper()
	keyer, err := ratelimit.NewKeyer(testkit.Random(seed))
	if err != nil {
		t.Fatalf("NewKeyer: %v", err)
	}
	return keyer
}

// A keyer's keys hide their IDs: equal inputs give equal keys within one start, and a start with another salt gives
// other IDs, as does another scope or another ID.
func TestKeyer(t *testing.T) {
	type input struct {
		seed  string
		class ratelimit.Class
		scope ratelimit.Scope
		id    string
	}
	home := input{"boot one", "write", ratelimit.ScopeNetwork64, "2001:db8:1234:5678::/64"}
	tests := []struct {
		name          string
		first, second input
		equal         bool
	}{
		{"the same start, the same network", home, home, true},
		{"another start", home, input{"boot two", home.class, home.scope, home.id}, false},
		{"another network", home, input{home.seed, home.class, home.scope, "2001:db8:1234:9999::/64"}, false},
		{"another scope", home, input{home.seed, home.class, ratelimit.ScopeNetwork48, home.id}, false},
		{"a scope's end moved into the ID", input{home.seed, "write", "ab", "c"}, input{home.seed, "write", "a", "bc"},
			false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			first := newKeyer(t, test.first.seed).Key(test.first.class, test.first.scope, test.first.id)
			second := newKeyer(t, test.second.seed).Key(test.second.class, test.second.scope, test.second.id)
			if first.Class != test.first.class || first.Scope != test.first.scope {
				t.Errorf("Key = %+v, want class %q and scope %q", first, test.first.class, test.first.scope)
			}
			if first.ID == "" || strings.Contains(first.ID, "2001:db8") {
				t.Errorf("Key's ID = %q, want a hash that doesn't hold the address", first.ID)
			}
			if (first.ID == second.ID) != test.equal {
				t.Errorf("IDs %q and %q: equal = %v, want %v", first.ID, second.ID, first.ID == second.ID, test.equal)
			}
		})
	}
}

// NewKeyer refuses randomness that runs out before a whole salt.
func TestNewKeyerRefusesShortRandomness(t *testing.T) {
	if _, err := ratelimit.NewKeyer(strings.NewReader("too short for a salt")); err == nil {
		t.Fatal("NewKeyer took 20 bytes of randomness for a salt")
	}
}

// A keyer prints as its type's name with every verb, so a log line that holds one never holds its salt.
func TestKeyerPrintsNoSalt(t *testing.T) {
	keyer := newKeyer(t, "boot one")
	for _, verb := range []string{"%v", "%+v", "%#v", "%s", "%x", "%d", "%q"} {
		for _, value := range []any{keyer, &keyer} {
			if got := fmt.Sprintf(verb, value); got != "ratelimit.Keyer" {
				t.Errorf("Sprintf(%q) = %q, want ratelimit.Keyer", verb, got)
			}
		}
	}
}

// A keyer not made by NewKeyer has no salt, so it panics rather than give keys anyone could make again.
func TestZeroKeyerPanics(t *testing.T) {
	defer func() {
		if recover() == nil {
			t.Fatal("the zero Keyer made a key")
		}
	}()
	var keyer ratelimit.Keyer
	keyer.Key("write", ratelimit.ScopeNetwork64, "2001:db8::/64")
}
