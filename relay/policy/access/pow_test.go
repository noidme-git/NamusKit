package access_test

import (
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy/access"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// nip13Example is NIP-13's mined example, as the NIP publishes it: its ID starts with five zero digits and then a 6
// (0110), so it has 21 leading zero bits, one more than the 20 its nonce tag commits.
const nip13Example = `{"id":"000006d8c378af1779d2feebc7603a125d99eca0ccf1085959b307f64e5dd358",` +
	`"pubkey":"a48380f4cfcc1ad5378294fcac36439770f9c878dd880ffa94bb74ea54a6f243","created_at":1651794653,` +
	`"kind":1,"tags":[["nonce","776797","20"]],"content":"It's just me mining my own business",` +
	`"sig":"284622fc0a3f4f1303455d5175f7ba962a3300d136085b9566801bc2e0699de0` +
	`c7e31e44c81fb40ad9049173742e904713c3594a1da0fc5d2382a25c11aba977"}`

// IDs with a known number of leading zero bits: four for each zero digit, and none for the f after them.
var (
	twelveBits  = "000" + strings.Repeat("f", 61)
	sixteenBits = "0000" + strings.Repeat("f", 60)
)

// powStep is the pow rule with options.
func powStep(options string) step {
	return step{"pow", options}
}

func TestPowTakesTheWorkItsFloorsAsk(t *testing.T) {
	example, err := nostr.ParseEvent([]byte(nip13Example))
	if err != nil {
		t.Fatal(err)
	}
	lucky := event(1, sixteenBits, []string{"nonce", "1", "4"})
	honest := event(1, sixteenBits, []string{"nonce", "1", "16"})
	bare := event(1, sixteenBits)
	tests := []struct {
		name    string
		options string
		event   nostr.Event
		want    string
	}{
		{"NIP-13's example meets the 20 it commits", `{"floors":[{"kinds":[1],"minBits":20,"committed":true}]}`,
			example, ""},
		{"NIP-13's example's lucky 21st bit doesn't count against a committed floor",
			`{"floors":[{"kinds":[1],"minBits":21,"committed":true}]}`, example,
			"pow: proof of work below 21 bits [pow]"},
		{"NIP-13's example's 21 bits count when the floor asks no commitment", `{"floors":[{"kinds":[1],"minBits":21}]}`,
			example, ""},
		{"a lucky hash with a low committed target counts as its target",
			`{"floors":[{"kinds":[1],"minBits":8,"committed":true}]}`, lucky, "pow: proof of work below 8 bits [pow]"},
		{"a hash that meets the target it commits", `{"floors":[{"kinds":[1],"minBits":16,"committed":true}]}`, honest,
			""},
		{"no committed target counts as no work", `{"floors":[{"kinds":[1],"minBits":8,"committed":true}]}`, bare,
			"pow: proof of work below 8 bits [pow]"},
		{"without a commitment, the leading zeros count", `{"floors":[{"kinds":[1],"minBits":16}]}`, bare, ""},
		{"one bit short", `{"floors":[{"kinds":[1],"minBits":17}]}`, bare, "pow: proof of work below 17 bits [pow]"},
		{"a kind no floor names", `{"floors":[{"kinds":[30402],"minBits":30}]}`, example, ""},
		{"the largest kind NIP-01 has", `{"floors":[{"kinds":[65535],"minBits":17}]}`, event(65535, sixteenBits),
			"pow: proof of work below 17 bits [pow]"},
		{"every floor that applies is met, and the answer asks the highest",
			`{"floors":[{"kinds":[1],"minBits":24},{"kinds":[1,7],"minBits":28,"committed":true}]}`, honest,
			"pow: proof of work below 28 bits [pow]"},
		{"a lower floor failing asks the highest that applies",
			`{"floors":[{"kinds":[1],"minBits":8,"committed":true},{"kinds":[1],"minBits":16}]}`, bare,
			"pow: proof of work below 16 bits [pow]"},
		{"the profile's words, with the floor's bits",
			`{"floors":[{"kinds":[1],"minBits":20}],"words":"mine {bits} bits first"}`, bare,
			"pow: mine 20 bits first [pow]"},
		{"the profile's ID", `{"id":"work","floors":[{"kinds":[1],"minBits":20}]}`, bare,
			"pow: proof of work below 20 bits [work]"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			c := chainOf(t, nil, powStep(test.options))
			if got := answer(c, input(test.event, "network:a", noon), &policytest.Facts{}); got != test.want {
				t.Errorf("got %q, want %q", got, test.want)
			}
		})
	}
}

func TestPowAsksMoreOfNewKeys(t *testing.T) {
	const options = `{"floors":[{"kinds":[1],"minBits":8},{"kinds":[1],"minBits":16,"youngerThan":"7d"}]}`
	const refused = "pow: proof of work below 16 bits [pow]"
	firstSeen := noon.Add(-30 * 24 * time.Hour)
	band := 7 * 24 * time.Hour
	twelve := event(1, twelveBits)
	tests := []struct {
		name string
		seen map[string]time.Time
		now  time.Time
		want string
	}{
		{"a key the relay never saw is new", nil, noon, refused},
		{"a second before its band ends", map[string]time.Time{alice: firstSeen}, firstSeen.Add(band - time.Second),
			refused},
		{"as its band ends", map[string]time.Time{alice: firstSeen}, firstSeen.Add(band), ""},
		{"long after", map[string]time.Time{alice: firstSeen}, noon, ""},
		{"another key's age is not its", map[string]time.Time{bob: firstSeen}, noon, refused},
	}
	c := chainOf(t, nil, powStep(options))
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			facts := &policytest.Facts{Seen: test.seen}
			if got := answer(c, input(twelve, "network:a", test.now), facts); got != test.want {
				t.Errorf("got %q, want %q", got, test.want)
			}
		})
	}
}

func TestPowWithoutRuleReferencesGivesTheWordsAlone(t *testing.T) {
	c, err := build(false, nil, powStep(`{"floors":[{"kinds":[1],"minBits":20}]}`))
	if err != nil {
		t.Fatal(err)
	}
	got := answer(c, input(event(1, sixteenBits), "network:a", noon), &policytest.Facts{})
	if want := "pow: proof of work below 20 bits"; got != want {
		t.Errorf("got %q, want %q", got, want)
	}
}

func TestPowRefusesOptionsAtTheirPaths(t *testing.T) {
	const at = "$.rules[0].options"
	checkRefusals(t, "pow", nil, []refusalTest{
		{"no floors", `{}`, strict.Errors{{Path: at + ".floors", Problem: access.NoFloors}}},
		{"an empty list of floors", `{"floors":[]}`, strict.Errors{{Path: at + ".floors", Problem: access.NoFloors}}},
		{"a floor with no kinds", `{"floors":[{"minBits":8}]}`,
			strict.Errors{{Path: at + ".floors[0].kinds", Problem: access.NoKinds}}},
		{"a kind past NIP-01's 65,535, as a mistyped 30402", `{"floors":[{"kinds":[1,304020],"minBits":8}]}`,
			strict.Errors{{Path: at + ".floors[0].kinds[1]", Problem: nostr.OutOfRange}}},
		{"a kind below none", `{"floors":[{"kinds":[-1],"minBits":8}]}`,
			strict.Errors{{Path: at + ".floors[0].kinds[0]", Problem: nostr.OutOfRange}}},
		{"a floor of no bits", `{"floors":[{"kinds":[1]}]}`,
			strict.Errors{{Path: at + ".floors[0].minBits", Problem: access.BadBits}}},
		{"a floor past an ID's 256 bits", `{"floors":[{"kinds":[1],"minBits":8},{"kinds":[1],"minBits":257}]}`,
			strict.Errors{{Path: at + ".floors[1].minBits", Problem: access.BadBits}}},
		{"a band of no time", `{"floors":[{"kinds":[1],"minBits":8,"youngerThan":"0s"}]}`,
			strict.Errors{{Path: at + ".floors[0].youngerThan", Problem: access.BadAge}}},
		{"words that aren't one line", `{"floors":[{"kinds":[1],"minBits":8}],"words":"a\nb"}`,
			strict.Errors{{Path: at + ".words", Problem: profile.BadWords}}},
		{"a misspelt option", `{"floor":[{"kinds":[1],"minBits":8}]}`,
			strict.Errors{{Path: at + ".floor", Problem: strict.UnknownKey}}},
	})
}
