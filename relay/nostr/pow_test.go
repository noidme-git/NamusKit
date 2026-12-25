package nostr_test

import (
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

// NIP-13's mined example, as the NIP publishes it: its ID starts with five zero digits and then a 6 (0110), so it
// has 21 leading zero bits, one more than the 20 its nonce tag commits. It's a lucky hash: it counts as 20.
const nip13Example = `{"id":"000006d8c378af1779d2feebc7603a125d99eca0ccf1085959b307f64e5dd358",` +
	`"pubkey":"a48380f4cfcc1ad5378294fcac36439770f9c878dd880ffa94bb74ea54a6f243","created_at":1651794653,` +
	`"kind":1,"tags":[["nonce","776797","20"]],"content":"It's just me mining my own business",` +
	`"sig":"284622fc0a3f4f1303455d5175f7ba962a3300d136085b9566801bc2e0699de0` +
	`c7e31e44c81fb40ad9049173742e904713c3594a1da0fc5d2382a25c11aba977"}`

func TestNIP13sMinedExample(t *testing.T) {
	event, err := nostr.ParseEvent([]byte(nip13Example))
	if err != nil {
		t.Fatalf("ParseEvent: %v", err)
	}
	if err := event.Verify(); err != nil {
		t.Fatalf("Verify: %v", err)
	}
	if got := event.Difficulty(); got != 21 {
		t.Errorf("Difficulty: got %d, want 21", got)
	}
	if got, ok := event.CommittedTarget(); got != 20 || !ok {
		t.Errorf("CommittedTarget: got %d, %v; want 20, true", got, ok)
	}
}

// NIP-13's difficulty is the number of leading zero bits of the ID: four for each leading zero digit, then those of
// the first digit that isn't zero.
func TestDifficulty(t *testing.T) {
	tests := []struct {
		name, id string
		want     int
	}{
		{"NIP-13's 36", "000000000e9d97a1ab09fc381030b346cdd7a142ad57e6df0b46dc9bef6c7e2d", 36},
		{"NIP-13's 10, 002f…", "002f" + strings.Repeat("f", 60), 10},
		{"no zero bits", strings.Repeat("f", 64), 0},
		{"an 8 first", "8" + strings.Repeat("0", 63), 0},
		{"a 7 first", "7" + strings.Repeat("f", 63), 1},
		{"a 3 first", "3" + strings.Repeat("f", 63), 2},
		{"a 1 first", "1" + strings.Repeat("f", 63), 3},
		{"every bit zero", strings.Repeat("0", 64), 256},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := (nostr.Event{ID: test.id}).Difficulty(); got != test.want {
				t.Errorf("Difficulty: got %d, want %d", got, test.want)
			}
		})
	}
}

// The target is the second value, after the nonce, of the first nonce tag with a value: a decimal from 0 to 256, the
// bits an ID has.
func TestCommittedTarget(t *testing.T) {
	event := func(tags ...[]string) nostr.Event { return nostr.Event{Tags: tags} }
	tests := []struct {
		name   string
		event  nostr.Event
		want   int
		wantOK bool
	}{
		{"NIP-13's tag", event([]string{"nonce", "776797", "20"}), 20, true},
		{"a target of 0", event([]string{"nonce", "1", "0"}), 0, true},
		{"a target of 256", event([]string{"nonce", "1", "256"}), 256, true},
		{"the first nonce tag's", event([]string{"nonce", "1", "8"}, []string{"nonce", "2", "30"}), 8, true},
		{"a nonce tag with only its name, then one", event([]string{"nonce"}, []string{"nonce", "2", "16"}), 16, true},
		{"no nonce tag", event([]string{"t", "x"}), 0, false},
		{"a nonce with no target", event([]string{"nonce", "776797"}), 0, false},
		{"a target past 256", event([]string{"nonce", "1", "257"}), 0, false},
		{"a target below 0", event([]string{"nonce", "1", "-1"}), 0, false},
		{"a target with a sign", event([]string{"nonce", "1", "+8"}), 0, false},
		{"a target with a leading zero", event([]string{"nonce", "1", "08"}), 0, false},
		{"a target that isn't a number", event([]string{"nonce", "1", "twenty"}), 0, false},
		{"an empty target", event([]string{"nonce", "1", ""}), 0, false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, ok := test.event.CommittedTarget()
			if got != test.want || ok != test.wantOK {
				t.Errorf("CommittedTarget: got %d, %v; want %d, %v", got, ok, test.want, test.wantOK)
			}
		})
	}
}
