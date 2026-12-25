package main

import (
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

// networkQuotaRule lets one key a day start its first listing from each network.
const networkQuotaRule = `{"rule": "quota", "options": {"kinds": [30402], "newKeysPerNetworkPerDay": 1}}`

// tooManyNewKeys are the words of the network quota's refusal.
const tooManyNewKeys = "rate-limited: too many new keys from this network today"

// newListing is a listing (kind 30402) at the d tag d, made at made, as the key seed names signs it.
func newListing(t *testing.T, seed string, made time.Time, d string) nostr.Event {
	t.Helper()
	return signedEvent(t, seed, 30402, made, [][]string{{"d", d}}, "for sale")
}

// stateText is the text of every file in the state folder, one after another.
func stateText(t *testing.T, state string) string {
	t.Helper()
	var text strings.Builder
	err := filepath.WalkDir(state, func(path string, entry fs.DirEntry, err error) error {
		if err != nil || entry.IsDir() {
			return err
		}
		data, err := os.ReadFile(path)
		text.Write(data)
		return err
	})
	if err != nil {
		t.Fatal(err)
	}
	return text.String()
}

// networkNames are the names of the networks the network quota counted, as the facts' text gives them in its
// tallies: each a keyed hash, as 32 lowercase hex digits.
func networkNames(facts string) []string {
	var names []string
	for _, found := range regexp.MustCompile(`"quota:network:([0-9a-f]{32})"`).FindAllStringSubmatch(facts, -1) {
		names = append(names, found[1])
	}
	return names
}

func TestTheProgramNamesANetworkByAKeyedHashAndKeepsNoAddress(t *testing.T) {
	flags := policyFlags(t, profileJSON("", kindsRule, networkQuotaRule))
	p := startPolicy(t, flags...)
	bikes := [...]nostr.Event{
		newListing(t, "alice", clockAt(10, 0, 0), "bike"),
		newListing(t, "bob", clockAt(10, 0, 0), "bike"),
		newListing(t, "carol", clockAt(10, 0, 0), "bike"),
		newListing(t, "dave", clockAt(10, 0, 0), "bike"),
		newListing(t, "erin", clockAt(10, 0, 0), "bike"),
		newListing(t, "frank", clockAt(10, 0, 0), "bike"),
		newListing(t, "grace", clockAt(10, 0, 0), "bike"),
	}
	talk(t, p, []exchange{
		{"the first new key from a /64", newRequest(t, bikes[0], clockAt(10, 0, 0), homeAddress), accepted(bikes[0])},
		{"the next from another address in it", newRequest(t, bikes[1], clockAt(10, 0, 0), neighbourAddress),
			refused(bikes[1], tooManyNewKeys)},
		{"the first from another /64", newRequest(t, bikes[2], clockAt(10, 0, 0), otherAddress), accepted(bikes[2])},
		{"the first from an IPv4 address", newRequest(t, bikes[3], clockAt(10, 0, 0), shopAddress), accepted(bikes[3])},
		{"the next from it", newRequest(t, bikes[4], clockAt(10, 0, 0), shopAddress), refused(bikes[4], tooManyNewKeys)},
		{"the next from it, mapped into IPv6", newRequest(t, bikes[5], clockAt(10, 0, 0), "::ffff:"+shopAddress),
			refused(bikes[5], tooManyNewKeys)},
		{"the first from the next IPv4 address", newRequest(t, bikes[6], clockAt(10, 0, 0), cafeAddress),
			accepted(bikes[6])},
	})
	log, status := p.end()
	if status != 0 {
		t.Errorf("the program ended with status %d, want 0", status)
	}
	facts := stateText(t, flags[3])
	if len(networkNames(facts)) == 0 {
		t.Errorf("the facts name no network the quota counted:\n%s", facts)
	}
	// Each address, its network, and each as hex digits, as a program that kept them might write them.
	for _, address := range []string{"2001:db8", "2001:0db8", "203.0.113", "20010db800010002", "cb007107"} {
		if strings.Contains(facts, address) {
			t.Errorf("the facts hold %q", address)
		}
		if strings.Contains(log, address) {
			t.Errorf("the log holds %q", address)
		}
	}
}

func TestEachStartNamesANetworkAnew(t *testing.T) {
	var names []string
	for range 2 {
		flags := policyFlags(t, profileJSON("", kindsRule, networkQuotaRule))
		p := startPolicy(t, flags...)
		bike := newListing(t, "alice", clockAt(10, 0, 0), "bike")
		talk(t, p, []exchange{{"a new key's first listing", newRequest(t, bike, clockAt(10, 0, 0), homeAddress),
			accepted(bike)}})
		endQuietly(t, p)
		named := networkNames(stateText(t, flags[3]))
		if len(named) == 0 {
			t.Fatal("the facts name no network the quota counted")
		}
		names = append(names, named[0])
	}
	if names[0] == names[1] {
		t.Errorf("two starts named one network alike, %s: its name isn't keyed anew at each start", names[0])
	}
}
