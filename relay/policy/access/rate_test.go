package access_test

import (
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/access"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// The rate tests' clock is the time each event is decided at, which a test sets, as a relay's plugin does for each
// event it reads: nothing sleeps.

// rateStep is the rate rule with options.
func rateStep(options string) step {
	return step{"rate", options}
}

// limited is a rate refusal of bucket, asking its sender to wait seconds, in the rule's own words.
func limited(bucket string, seconds int) string {
	return "rate-limited: too many events, try again later [rate." + bucket + " retry=" + strconv.Itoa(seconds) + "]"
}

// sent is one event a test sends: by whom, from where, when, and the answer it wants.
type sent struct {
	name    string
	author  string
	network string
	at      time.Duration // after noon
	want    string
}

func TestRateSpendsNothingOnAnEventRefusedEarlier(t *testing.T) {
	c := chainOf(t, nil, powStep(`{"floors":[{"kinds":[1],"minBits":8}]}`),
		rateStep(`{"network":{"burst":2,"perSecond":1}}`))
	facts := &policytest.Facts{}
	unworked := event(1, strings.Repeat("f", 64))
	for attempt := range 5 {
		got := answer(c, input(unworked, "network:a", noon), facts)
		if want := "pow: proof of work below 8 bits [pow]"; got != want {
			t.Fatalf("unworked event %d: got %q, want %q", attempt+1, got, want)
		}
	}
	worked := event(1, sixteenBits)
	for index, want := range []string{"", "", limited("network", 1)} {
		if got := answer(c, input(worked, "network:a", noon), facts); got != want {
			t.Errorf("worked event %d: got %q, want %q", index+1, got, want)
		}
	}
}

// checkSent has c decide each event in order, by its author, of kind 1, from its network over IPv4, at its time
// after noon, and checks each answer.
func checkSent(t *testing.T, options string, events []sent) {
	t.Helper()
	c := chainOf(t, nil, rateStep(options))
	facts := &policytest.Facts{}
	for _, each := range events {
		ev := by(each.author, event(1, sixteenBits))
		if got := answer(c, input(ev, each.network, noon.Add(each.at)), facts); got != each.want {
			t.Errorf("%s: got %q, want %q", each.name, got, each.want)
		}
	}
}

func TestRatePacesEachNetwork(t *testing.T) {
	checkSent(t, `{"network":{"burst":3,"perSecond":0.5}}`, []sent{
		{"the burst's first", alice, "network:a", 0, ""},
		{"its second, by another key on the network", bob, "network:a", 0, ""},
		{"its third", alice, "network:a", 0, ""},
		{"one past the burst waits two seconds for a token", carol, "network:a", 0, limited("network", 2)},
		{"another network has a bucket of its own", alice, "network:b", 0, ""},
		{"a second on, half a token: a second more", alice, "network:a", time.Second, limited("network", 1)},
		{"two seconds on, a token", alice, "network:a", 2 * time.Second, ""},
		{"and none left", alice, "network:a", 2 * time.Second, limited("network", 2)},
		{"a clock that goes back refills nothing", alice, "network:a", time.Second, limited("network", 2)},
	})
}

func TestRatePacesEachKeyAcrossNetworks(t *testing.T) {
	checkSent(t, `{"key":{"burst":1,"perSecond":0.2}}`, []sent{
		{"alice's first, from home", alice, "network:a", 0, ""},
		{"alice's second, from elsewhere, waits five seconds", alice, "network:b", 0, limited("key", 5)},
		{"bob has a bucket of his own", bob, "network:b", 0, ""},
		{"alice, five seconds on", alice, "network:a", 5 * time.Second, ""},
	})
}

func TestRateTakesFromBothBucketsOrNeither(t *testing.T) {
	dave := strings.Repeat("d4", 32)
	checkSent(t, `{"network":{"burst":3,"perSecond":1},"key":{"burst":1,"perSecond":0.1}}`, []sent{
		{"alice's first", alice, "network:a", 0, ""},
		{"alice's second: her key's bucket is the stricter, and names itself", alice, "network:a", 0,
			limited("key", 10)},
		{"bob, on her network, which lent her refusal nothing", bob, "network:a", 0, ""},
		{"carol, on it too: its last token", carol, "network:a", 0, ""},
		{"dave, past the network's burst", dave, "network:a", 0, limited("network", 1)},
		{"alice, with both buckets short: the longer wait names its bucket", alice, "network:a", 0,
			limited("key", 10)},
	})
}

func TestRatePacesOnlyItsSourcesAndKinds(t *testing.T) {
	tests := []struct {
		name    string
		options string
		kind    nostr.Kind
		source  policy.SourceType
		network string
		want    []string // the answers to the event sent twice
	}{
		{"a kind it paces", `{"network":{"burst":1,"perSecond":1},"kinds":[1]}`, 1, policy.SourceIPv4, "network:a",
			[]string{"", limited("network", 1)}},
		{"a kind it doesn't", `{"network":{"burst":1,"perSecond":1},"kinds":[1]}`, 7, policy.SourceIPv4,
			"network:a", []string{"", ""}},
		{"IPv6, by default", `{"network":{"burst":1,"perSecond":1}}`, 1, policy.SourceIPv6, "network:c",
			[]string{"", limited("network", 1)}},
		{"an import, not by default", `{"network":{"burst":1,"perSecond":1}}`, 1, policy.SourceImport, "",
			[]string{"", ""}},
		{"a sync, not by default", `{"network":{"burst":1,"perSecond":1}}`, 1, policy.SourceSync, "",
			[]string{"", ""}},
		{"imports, when the profile paces them, share the bucket of no network",
			`{"network":{"burst":1,"perSecond":1},"sources":["Import"]}`, 1, policy.SourceImport, "",
			[]string{"", limited("network", 1)}},
		{"IPv4, when the profile paces only imports", `{"network":{"burst":1,"perSecond":1},"sources":["Import"]}`,
			1, policy.SourceIPv4, "network:a", []string{"", ""}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			c := chainOf(t, nil, rateStep(test.options))
			in := input(event(test.kind, sixteenBits), test.network, noon)
			in.Source.Type = test.source
			facts := &policytest.Facts{}
			for index, want := range test.want {
				if got := answer(c, in, facts); got != want {
					t.Errorf("send %d: got %q, want %q", index+1, got, want)
				}
			}
		})
	}
}

func TestRateAnswersInTheProfilesWords(t *testing.T) {
	tests := []struct {
		name     string
		ruleRefs bool
		options  string
		want     string
	}{
		{"its words and ID, with the retry", true,
			`{"id":"writes","network":{"burst":1,"perSecond":3},"words":"slow down, please"}`,
			"rate-limited: slow down, please [writes.network retry=1]"},
		{"the words alone without rule references", false, `{"network":{"burst":1,"perSecond":3}}`,
			"rate-limited: too many events, try again later"},
		{"a wait past the longest retry a reason gives asks the longest", true,
			`{"network":{"burst":1,"perSecond":1e-10}}`,
			"rate-limited: too many events, try again later [rate.network retry=2147483647]"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			c, err := build(test.ruleRefs, nil, rateStep(test.options))
			if err != nil {
				t.Fatal(err)
			}
			facts := &policytest.Facts{}
			in := input(event(1, sixteenBits), "network:a", noon)
			answer(c, in, facts)
			if got := answer(c, in, facts); got != test.want {
				t.Errorf("got %q, want %q", got, test.want)
			}
		})
	}
}

func TestRateRefusesOptionsAtTheirPaths(t *testing.T) {
	const at = "$.rules[0].options"
	checkRefusals(t, "rate", nil, []refusalTest{
		{"no bucket", `{}`, strict.Errors{{Path: at, Problem: access.NoBuckets}}},
		{"a burst below one", `{"network":{"burst":0,"perSecond":1}}`,
			strict.Errors{{Path: at + ".network.burst", Problem: access.BadBurst}}},
		{"a rate of none", `{"key":{"burst":1,"perSecond":0}}`,
			strict.Errors{{Path: at + ".key.perSecond", Problem: access.BadRate}}},
		{"a rate below none", `{"key":{"burst":1,"perSecond":-1}}`,
			strict.Errors{{Path: at + ".key.perSecond", Problem: access.BadRate}}},
		{"a kind past NIP-01's 65,535", `{"network":{"burst":1,"perSecond":1},"kinds":[1,70000]}`,
			strict.Errors{{Path: at + ".kinds[1]", Problem: nostr.OutOfRange}}},
		{"an empty list of kinds, where leaving them out paces every kind",
			`{"network":{"burst":1,"perSecond":1},"kinds":[]}`,
			strict.Errors{{Path: at + ".kinds", Problem: access.NoKinds}}},
		{"no sources", `{"network":{"burst":1,"perSecond":1},"sources":[]}`,
			strict.Errors{{Path: at + ".sources", Problem: access.NoSources}}},
		{"a source the relay doesn't name", `{"network":{"burst":1,"perSecond":1},"sources":["IP4","IP5"]}`,
			strict.Errors{{Path: at + ".sources[1]", Problem: access.BadSource}}},
		{"words that aren't one line", `{"network":{"burst":1,"perSecond":1},"words":"a\nb"}`,
			strict.Errors{{Path: at + ".words", Problem: profile.BadWords}}},
		{"a misspelt bucket", `{"networks":{"burst":1,"perSecond":1}}`,
			strict.Errors{{Path: at + ".networks", Problem: strict.UnknownKey}}},
	})
}
