package testkit_test

import (
	"fmt"
	"net/netip"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/testkit"
)

// recorder is a test that keeps what it's told to report, so a test can read what Never.Check reported.
type recorder struct {
	testing.TB
	reported []string
}

// Helper does nothing: a recorder marks no frames.
func (r *recorder) Helper() {}

// Errorf keeps the report.
func (r *recorder) Errorf(format string, values ...any) {
	r.reported = append(r.reported, fmt.Sprintf(format, values...))
}

// sessionValues is what one test's session carried: a key, two IPv6 clients, one of them in networks whose groups
// end in zeros, and an IPv4 client, a cell and a note.
func sessionValues() *testkit.Never {
	never := &testkit.Never{}
	never.Key("alice's key", "3bf0c63fcb93463407af97a5e5ee64fa883d107ef9e558472c4eb9aaaefa459d")
	never.Address("a phone's address", netip.MustParseAddr("2001:db8:12:34:5:6:7:8"))
	never.Address("a laptop's address", netip.MustParseAddr("2001:db8::1"))
	never.Address("a shop's address", netip.MustParseAddr("203.0.113.7"))
	never.Cell("the listing's cell", "u4pruydqqvj")
	never.Text("the note", "A quokka on the plinth")
	return never
}

func TestNeverFindsEachValueInTheFormsALogLineMightGiveIt(t *testing.T) {
	tests := []struct {
		name, line string
		holds      string // the name of the value the line holds, as Check reports it
	}{
		{"a key", "kept 3bf0c63fcb93463407af97a5e5ee64fa883d107ef9e558472c4eb9aaaefa459d", "alice's key"},
		{"a key in capitals", "kept 3BF0C63FCB93463407AF97A5E5EE64FA883D107EF9E558472C4EB9AAAEFA459D", "alice's key"},
		{"a key cut short", "kept 3bf0c63fcb934634…", "alice's key"},
		{"a key cut to eight digits", "kept 3bf0c63f…", "alice's key"},
		{"an IPv6 address", "from 2001:db8:12:34:5:6:7:8", "a phone's address"},
		{"an IPv6 address written out", "from 2001:0db8:0012:0034:0005:0006:0007:0008", "a phone's address"},
		{"its /64", "from 2001:db8:12:34::/64", "a phone's address"},
		{"its /64 written out", "network 2001:0db8:0012:0034", "a phone's address"},
		{"its /64 as hex", "network 20010db800120034", "a phone's address"},
		{"its /48", "site 2001:db8:12::/48", "a phone's address"},
		{"its /48 written out", "site 2001:0db8:0012", "a phone's address"},
		{"its /48 as hex", "site 20010db80012", "a phone's address"},
		{"an address whose groups end in zeros", "from 2001:db8::1", "a laptop's address"},
		{"its /64, as RFC 5952 writes a run of zero groups", "network 2001:db8::/64", "a laptop's address"},
		{"its /48, the same", "site 2001:db8::/48", "a laptop's address"},
		{"its /64's first address", "network 2001:db8:: and its neighbours", "a laptop's address"},
		{"an IPv4 address", "from 203.0.113.7:41000", "a shop's address"},
		{"an IPv4 address mapped into IPv6", "from ::ffff:203.0.113.7", "a shop's address"},
		{"its /24", "from 203.0.113.0/24", "a shop's address"},
		{"an IPv4 address as hex", "network cb007107", "a shop's address"},
		{"a cell", "in u4pruydqqvj", "the listing's cell"},
		{"a coarser cell", "in u4pr", "the listing's cell"},
		{"the note", "said A quokka on the plinth", "the note"},
		{"a word of it, in another case", "said QUOKKA", "the note"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			r := &recorder{TB: t}
			sessionValues().Check(r, "a line of counts\n"+test.line+"\nanother line of counts")
			if len(r.reported) != 1 || !strings.Contains(r.reported[0], test.holds) ||
				!strings.Contains(r.reported[0], test.line) {
				t.Errorf("Check reported %q, want one report of %s in %q", r.reported, test.holds, test.line)
			}
		})
	}
}

func TestNeverReportsALineOnceForEachValueItHolds(t *testing.T) {
	r := &recorder{TB: t}
	sessionValues().Check(r, "u4pruydqqvj and its quokka, from 2001:db8:12:34:5:6:7:8, 2001:db8:12:34:5:6:7:8")
	if len(r.reported) != 3 {
		t.Errorf("Check reported %q, want one report each of the cell, the note and the address", r.reported)
	}
}

func TestNeverPassesALogThatHoldsNoneOfItsValues(t *testing.T) {
	r := &recorder{TB: t}
	log := strings.Join([]string{
		"relay-policy seconds=3600 accepted=2 held=1 refused.kinds=1 errors=0",
		"reload profile.json: kept the last good copy: --profile: $.rules[0].rule: a rule no package registered",
		"banfile bans.jsonl: skipped 1 line, and kept 0 lines out of the chain; the first: line 2: not an entry",
		"follow: reading again in 1s, failure 1 in a row: the relay is starting",
		// Runs of a value's characters shorter than Never looks for: three of the cell's, two of a word's, part of
		// each address's network, seven of the key's digits.
		"u4p, qu, 203.0, 2001:db8, 3bf0c63",
	}, "\n")
	sessionValues().Check(r, log)
	if len(r.reported) > 0 {
		t.Errorf("Check reported %q, want nothing", r.reported)
	}
}

func TestNeverReadsAnEventsTagsAsNostrWritesThem(t *testing.T) {
	bob := "a4ee9f1c4e2b6d1d1e0c9b2f7a1d3c5e7f9b0a2c4e6f8a0b2c4d6e8f0a1b3c5d"
	listing := "77b1c8b6f35a1e0d2c4b6a8f0e2d4c6b8a0f2e4d6c8b0a2f4e6d8c0b2a4f6e8d"
	never := &testkit.Never{}
	never.Tags("the listing's tags", [][]string{{"g", "u4pruydqqvj"}, {"p", bob, "wss://relay.example.org"},
		{"e", listing}, {"title", "Vintage theodolite"}, {"t"}, {}})
	tests := []struct{ name, line string }{
		{"a coarser cell of its g tag", "in u4pruy"},
		{"the key its p tag names, cut short", "to A4EE9F1C4E2B6D1D"},
		{"the event its e tag names", "about " + listing},
		{"a word of its title", "a theodolite"},
		{"the relay its p tag names", "via wss://relay.example.org"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			r := &recorder{TB: t}
			never.Check(r, test.line)
			if len(r.reported) != 1 || !strings.Contains(r.reported[0], "the listing's tags") {
				t.Errorf("Check reported %q, want one report of the listing's tags", r.reported)
			}
		})
	}
	r := &recorder{TB: t}
	never.Check(r, "relay-policy seconds=3600 accepted=1 refused.kinds=0 errors=0\nthe tags g, p, e, title and t")
	if len(r.reported) > 0 {
		t.Errorf("Check reported %q for lines that hold only the tags' names, want nothing", r.reported)
	}
}

func TestNeverTakesNoEmptyValue(t *testing.T) {
	r := &recorder{TB: t}
	never := &testkit.Never{}
	never.Key("no key", "")
	never.Text("no text", "")
	never.Cell("no cell", "")
	never.Check(r, "a line\n\nanother")
	if !slices.Equal(r.reported, []string(nil)) {
		t.Errorf("Check reported %q, want nothing for empty values", r.reported)
	}
}

// A text shorter than a word Never looks for, such as a reaction's "+", says nothing a log line could give away, and
// would stand in any line.
func TestNeverLooksForNoTextShorterThanAWord(t *testing.T) {
	r := &recorder{TB: t}
	never := &testkit.Never{}
	never.Text("a reaction", "+")
	never.Text("a greeting", "hi!")
	never.Check(r, "relay-policy seconds=3600 accepted=1+2 hi!")
	if len(r.reported) > 0 {
		t.Errorf("Check reported %q, want nothing for texts of fewer than four characters", r.reported)
	}
}

func TestNeverReadsWhatAnEventCarries(t *testing.T) {
	id := "77b1c8b6f35a1e0d2c4b6a8f0e2d4c6b8a0f2e4d6c8b0a2f4e6d8c0b2a4f6e8d"
	sig := "5a1e0d2c4b6a8f0e2d4c6b8a0f2e4d6c8b0a2f4e6d8c0b2a4f6e8d77b1c8b6f3" +
		"0e2d4c6b8a0f2e4d6c8b0a2f4e6d8c0b2a4f6e8d77b1c8b6f35a1e0d2c4b6a8f"
	author := "3bf0c63fcb93463407af97a5e5ee64fa883d107ef9e558472c4eb9aaaefa459d"
	never := &testkit.Never{}
	never.Event("the listing", id, sig, author, [][]string{{"g", "u4pruydqqvj"}}, "A brass theodolite")
	tests := []struct{ name, line, holds string }{
		{"its ID", "about 77b1c8b6f35a1e0d", "the listing's ID"},
		{"its signature", "signed 5A1E0D2C4B6A8F0E", "the listing's signature"},
		{"its author", "by 3bf0c63fcb934634", "the listing's author"},
		{"its tags' cell", "in u4pruy", "the listing's tags"},
		{"a word of its content", "a theodolite", "the listing's content"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			r := &recorder{TB: t}
			never.Check(r, test.line)
			if len(r.reported) != 1 || !strings.Contains(r.reported[0], test.holds) {
				t.Errorf("Check reported %q, want one report of %s", r.reported, test.holds)
			}
		})
	}
}
