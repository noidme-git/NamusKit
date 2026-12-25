package bans_test

import (
	"errors"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// Values the tests ban: keys, IDs and hashes as 64 lowercase hex digits.
var (
	keyA  = strings.Repeat("a", 64)
	keyB  = strings.Repeat("b", 64)
	idC   = strings.Repeat("c", 64)
	idD   = strings.Repeat("d", 64)
	hashE = strings.Repeat("e", 64)
)

// day is the date the tests' entries are made on.
var day = time.Date(2026, 12, 1, 0, 0, 0, 0, time.UTC)

// entry is a ban of value, of subject, for why, made at day plus at.
func entry(subject bans.Subject, value, why string, at time.Duration) bans.Entry {
	return bans.Entry{Subject: subject, Value: value, Why: why, Ticket: "T-1", At: day.Add(at)}
}

// lift is a lifting entry of value, of subject, made at day plus at.
func lift(subject bans.Subject, value string, at time.Duration) bans.Entry {
	e := entry(subject, value, "appeal.upheld", at)
	e.Lift = true
	return e
}

// until is e, lapsing at day plus at.
func until(e bans.Entry, at time.Duration) bans.Entry {
	e.Until = day.Add(at)
	return e
}

// listOf is the list a ban file of entries, appended in that order, gives; it fails the test on any problem.
func listOf(t *testing.T, entries ...bans.Entry) *bans.List {
	t.Helper()
	data, err := bans.Parse(nil).Append(entries...)
	if err != nil {
		t.Fatalf("Append: %v", err)
	}
	list, problems := parseFile(data)
	if len(problems) != 0 {
		t.Fatalf("Parse of what Append wrote: %v", problems)
	}
	return list
}

// parseFile parses a ban file, giving the list and its problems.
func parseFile(data []byte) (*bans.List, []bans.Problem) {
	list := bans.Parse(data)
	return list, list.Problems()
}

func TestMatch(t *testing.T) {
	list := listOf(t,
		until(entry(bans.Key, keyA, "spam.repeat", 0), 48*time.Hour),
		entry(bans.Key, keyB, "scam.advance-fee", 0),
		lift(bans.Key, keyB, time.Hour),
		entry(bans.Event, idC, "listing.prohibited", 0),
		lift(bans.Event, idC, time.Hour),
		entry(bans.Event, idC, "listing.prohibited", 2*time.Hour),
		entry(bans.Network, "203.0.113.0/24", "abuse.flood", 0),
		entry(bans.Network, "2001:db8::/32", "abuse.wide", 0),
		entry(bans.Network, "2001:db8:1::/48", "abuse.flood", 0),
		entry(bans.Network, "192.0.2.0/24", "abuse.wide", 0),
		entry(bans.Network, "192.0.2.128/25", "abuse.flood", 0),
		lift(bans.Network, "192.0.2.128/25", time.Hour),
		entry(bans.Address, "30402:"+keyB+":bike:red", "listing.prohibited", 0),
		entry(bans.Hash, hashE, "blob.illegal", 0),
		entry(bans.Device, idD, "device.abuse", 0),
		entry(bans.Held, idD, "hold.report", 0),
	)
	tests := []struct {
		name    string
		subject bans.Subject
		value   string
		at      time.Duration // after day
		want    string        // the matching entry's why; empty for none; for a network, the narrowest in force
	}{
		{"a key before its until", bans.Key, keyA, 47 * time.Hour, "spam.repeat"},
		{"a key at its until", bans.Key, keyA, 48 * time.Hour, ""},
		{"a key after its until", bans.Key, keyA, 49 * time.Hour, ""},
		{"a lifted key", bans.Key, keyB, 2 * time.Hour, ""},
		{"an event banned again after a lift", bans.Event, idC, 3 * time.Hour, "listing.prohibited"},
		{"an address in a network", bans.Network, "203.0.113.77", 0, "abuse.flood"},
		{"an IPv4 address written as IPv6", bans.Network, "::ffff:203.0.113.77", 0, "abuse.flood"},
		{"an address in two networks", bans.Network, "2001:db8:1:ffff::1", 0, "abuse.flood"},
		{"an address in the wider network alone", bans.Network, "2001:db8:2::1", 0, "abuse.wide"},
		{"an address whose narrower network is lifted", bans.Network, "192.0.2.200", 2 * time.Hour, "abuse.wide"},
		{"an address outside every network", bans.Network, "198.51.100.1", 0, ""},
		{"text that isn't an address", bans.Network, "203.0.113.0/24", 0, ""},
		{"an address, kind:pubkey:d", bans.Address, "30402:" + keyB + ":bike:red", 0, "listing.prohibited"},
		{"another d", bans.Address, "30402:" + keyB + ":bike", 0, ""},
		{"a blob's hash", bans.Hash, hashE, 0, "blob.illegal"},
		{"a device's value", bans.Device, idD, 0, "device.abuse"},
		{"a held event", bans.Held, idD, 0, "hold.report"},
		{"a value of another subject", bans.Event, idD, 0, ""},
		{"a key in capitals", bans.Key, strings.ToUpper(keyA), 0, ""},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, matched := list.Match(test.subject, test.value, day.Add(test.at))
			if matched != (test.want != "") || got.Why != test.want {
				t.Errorf("Match: %+v, %v; want why %q", got, matched, test.want)
			}
		})
	}
}

func TestMatchEvent(t *testing.T) {
	vanishedAt := day.Add(10 * time.Hour)
	list := listOf(t,
		entry(bans.Vanished, keyA, "request.vanish", 10*time.Hour),
		entry(bans.Key, keyB, "spam.repeat", 0),
		entry(bans.Held, idC, "hold.report", 0),
		entry(bans.Event, idD, "listing.prohibited", 0),
		entry(bans.Address, "30402:"+keyA+":bike", "listing.prohibited", 0),
		entry(bans.Held, hashE, "hold.report", 0),
		entry(bans.Event, hashE, "listing.prohibited", 0),
	)
	now := day.Add(24 * time.Hour)
	tests := []struct {
		name string
		ev   nostr.Event
		want string // the matching entry's why; empty for none
	}{
		{"a vanished key's event dated before it vanished",
			nostr.Event{ID: idC, PubKey: keyA, CreatedAt: vanishedAt.Unix() - 1, Kind: 1}, "request.vanish"},
		{"a vanished key's event dated as it vanished",
			nostr.Event{ID: strings.Repeat("1", 64), PubKey: keyA, CreatedAt: vanishedAt.Unix(), Kind: 1}, ""},
		{"a vanished key's event dated after it vanished",
			nostr.Event{ID: strings.Repeat("1", 64), PubKey: keyA, CreatedAt: vanishedAt.Unix() + 1, Kind: 1}, ""},
		{"a banned key's event", nostr.Event{ID: strings.Repeat("1", 64), PubKey: keyB, Kind: 1}, "spam.repeat"},
		{"a banned event", nostr.Event{ID: idD, PubKey: strings.Repeat("2", 64), Kind: 1}, "listing.prohibited"},
		{"a held event", nostr.Event{ID: idC, PubKey: strings.Repeat("2", 64), Kind: 1}, "hold.report"},
		{"an event both banned and held", nostr.Event{ID: hashE, PubKey: strings.Repeat("2", 64), Kind: 1},
			"listing.prohibited"},
		{"a new version at a banned address", nostr.Event{ID: strings.Repeat("1", 64), PubKey: keyA,
			CreatedAt: vanishedAt.Unix() + 60, Kind: 30402, Tags: [][]string{{"d", "bike"}}}, "listing.prohibited"},
		{"another address of that key", nostr.Event{ID: strings.Repeat("1", 64), PubKey: keyA,
			CreatedAt: vanishedAt.Unix() + 60, Kind: 30402, Tags: [][]string{{"d", "car"}}}, ""},
		{"an event nothing bans", nostr.Event{ID: strings.Repeat("1", 64), PubKey: strings.Repeat("2", 64),
			Kind: 1}, ""},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, matched := list.MatchEvent(test.ev, now)
			if matched != (test.want != "") || got.Why != test.want {
				t.Errorf("MatchEvent: %+v, %v; want why %q", got, matched, test.want)
			}
		})
	}
}

func TestParseKeepsWhatAppendWrote(t *testing.T) {
	entries := []bans.Entry{
		until(entry(bans.Key, keyA, "spam.repeat", 0), 48*time.Hour),
		lift(bans.Key, keyA, time.Hour),
		entry(bans.Address, "30402:"+keyB+`:a "quoted" d, <with> & `+"é\n", "listing.prohibited", 0),
	}
	data, err := bans.Parse(nil).Append(entries...)
	if err != nil {
		t.Fatal(err)
	}
	if got := strings.Count(string(data), "\n"); got != len(entries) {
		t.Errorf("Append wrote %d lines, want %d", got, len(entries))
	}
	testkit.CheckSeeds(t, "FuzzParse", data)
	list, problems := parseFile(data)
	if len(problems) != 0 {
		t.Fatalf("problems %v", problems)
	}
	if got := list.Entries(); !slices.EqualFunc(got, entries, sameEntry) {
		t.Errorf("Parse gave %+v, want %+v", got, entries)
	}
}

// sameEntry reports whether two entries hold the same decision.
func sameEntry(a, b bans.Entry) bool {
	return a.Subject == b.Subject && a.Value == b.Value && a.Lift == b.Lift && a.Why == b.Why &&
		a.Ticket == b.Ticket && a.At.Equal(b.At) && a.Until.Equal(b.Until)
}

func TestParseLeavesOutWhatItCantRead(t *testing.T) {
	data, err := bans.Parse(nil).Append(entry(bans.Key, keyA, "spam.repeat", 0), entry(bans.Key, keyB,
		"spam.repeat", 0))
	if err != nil {
		t.Fatal(err)
	}
	lines := strings.SplitAfter(string(data), "\n")
	first, second := lines[0], lines[1]
	tests := []struct {
		name string
		data string
		keys []string // the keys the list bans
		want []bans.Problem
	}{
		{"an empty file", "", nil, nil},
		{"a line that isn't JSON", first + "not json\n" + second, []string{keyA, keyB},
			[]bans.Problem{{Line: 2, Fault: bans.Unreadable}}},
		{"an empty line, which is nothing", first + "\n" + second, []string{keyA, keyB}, nil},
		{"only an empty line, as echo makes a new file", "\n", nil, nil},
		{"a line of spaces", first + "  \n" + second, []string{keyA, keyB},
			[]bans.Problem{{Line: 2, Fault: bans.Unreadable}}},
		{"a key in another case", strings.Replace(first, `"why"`, `"Why"`, 1) + second,
			[]string{keyB}, []bans.Problem{{Line: 1, Fault: bans.Unreadable}}},
		{"a subject this reader doesn't know", strings.Replace(first, `"key"`, `"colour"`, 1), nil,
			[]bans.Problem{{Line: 1, Fault: bans.Unreadable}}},
		{"another version", strings.Replace(first, `"v":1`, `"v":2`, 1), nil,
			[]bans.Problem{{Line: 1, Fault: bans.Unreadable}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParse", []byte(test.data))
			list, problems := parseFile([]byte(test.data))
			if !slices.Equal(problems, test.want) {
				t.Errorf("problems %v, want %v", problems, test.want)
			}
			for _, key := range []string{keyA, keyB} {
				if _, banned := list.Match(bans.Key, key, day); banned != slices.Contains(test.keys, key) {
					t.Errorf("key %.4s… banned: %v", key, banned)
				}
			}
		})
	}
}

func TestALastLineWithNoNewline(t *testing.T) {
	data, err := bans.Parse(nil).Append(entry(bans.Key, keyA, "spam.repeat", 0), entry(bans.Key, keyB,
		"spam.repeat", 0))
	if err != nil {
		t.Fatal(err)
	}
	lines := strings.SplitAfter(string(data), "\n")
	first, second := lines[0], strings.TrimSuffix(lines[1], "\n")
	tests := []struct {
		name string
		data string
		keys []string // the keys the list bans
		want []bans.Problem
		torn int // the bytes of a torn last line
	}{
		{"the start of a line, which a writer stopped in the middle of its write leaves", first +
			second[:len(second)/2], []string{keyA}, nil, len(second) / 2},
		{"the start of a line's first key", first + `{"v":`, []string{keyA}, nil, len(`{"v":`)},
		{"a whole line that lost its newline, as an editor may save it", first + second,
			[]string{keyA, keyB}, nil, 0},
		{"the only line, which lost its newline", strings.TrimSuffix(first, "\n"), []string{keyA}, nil, 0},
		{"a whole line edited, with no newline", first + strings.Replace(second, "spam.repeat", "spam.other", 1),
			[]string{keyA}, []bans.Problem{{Line: 2, Fault: bans.Edited}}, 0},
		{"a line written by hand, with no newline", first + "written by hand", []string{keyA},
			[]bans.Problem{{Line: 2, Fault: bans.Unreadable}}, 0},
		{"another file, of one line with no newline", `{"listen":"relay.example:443"}`, nil,
			[]bans.Problem{{Line: 1, Fault: bans.Unreadable}}, 0},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParse", []byte(test.data))
			list, problems := parseFile([]byte(test.data))
			if !slices.Equal(problems, test.want) {
				t.Errorf("problems %v, want %v", problems, test.want)
			}
			if got := list.Torn(); got != test.torn {
				t.Errorf("a torn last line of %d bytes, want %d", got, test.torn)
			}
			for _, key := range []string{keyA, keyB} {
				if _, banned := list.Match(bans.Key, key, day); banned != slices.Contains(test.keys, key) {
					t.Errorf("key %.4s… banned: %v", key, banned)
				}
			}
		})
	}
}

func TestEveryCutOfAWriteLeavesItsWholeLines(t *testing.T) {
	data, err := bans.Parse(nil).Append(entry(bans.Key, keyA, "spam.repeat", 0),
		until(entry(bans.Address, "30402:"+keyB+":a d", "listing.prohibited", time.Minute), time.Hour),
		lift(bans.Key, keyA, 2*time.Minute))
	if err != nil {
		t.Fatal(err)
	}
	var ends []int // where each line ends, after its newline
	for at, b := range data {
		if b == '\n' {
			ends = append(ends, at+1)
		}
	}
	for cut := range len(data) + 1 {
		whole, start := 0, 0 // the lines the cut leaves whole, and where the line it falls in starts
		for whole < len(ends) && ends[whole] <= cut {
			start = ends[whole]
			whole++
		}
		wantEntries, wantTorn := whole, cut-start
		if whole < len(ends) && cut == ends[whole]-1 { // only the newline is cut off: the line is whole
			wantEntries, wantTorn = whole+1, 0
		}
		list := bans.Parse(data[:cut])
		if got, problems := len(list.Entries()), list.Problems(); got != wantEntries || len(problems) != 0 ||
			list.Torn() != wantTorn {
			t.Fatalf("cut after %d bytes: %d entries, %v and a torn line of %d bytes; want %d, none and %d",
				cut, got, problems, list.Torn(), wantEntries, wantTorn)
		}
	}
}

func TestAppendRefuses(t *testing.T) {
	tests := []struct {
		name  string
		entry bans.Entry
		want  error
	}{
		{"a subject the list doesn't have", entry("colour", keyA, "spam.repeat", 0), bans.ErrSubject},
		{"a key that isn't hex", entry(bans.Key, strings.Repeat("g", 64), "spam.repeat", 0), bans.ErrValue},
		{"a key in capitals", entry(bans.Key, strings.ToUpper(keyA), "spam.repeat", 0), bans.ErrValue},
		{"a short ID", entry(bans.Event, idC[:63], "spam.repeat", 0), bans.ErrValue},
		{"a network with host bits", entry(bans.Network, "203.0.113.7/24", "abuse.flood", 0), bans.ErrValue},
		{"a network that's an address", entry(bans.Network, "203.0.113.7", "abuse.flood", 0), bans.ErrValue},
		{"an IPv4 network written as IPv6", entry(bans.Network, "::ffff:203.0.113.0/120", "abuse.flood", 0),
			bans.ErrValue},
		{"an IPv6 network in capitals", entry(bans.Network, "2001:DB8::/32", "abuse.flood", 0), bans.ErrValue},
		{"an address of a regular kind", entry(bans.Address, "1:"+keyA+":", "spam.repeat", 0), bans.ErrValue},
		{"an address with a capital key", entry(bans.Address, "30402:"+strings.ToUpper(keyA)+":x", "spam.repeat",
			0), bans.ErrValue},
		{"an address with text that isn't UTF-8", entry(bans.Address, "30402:"+keyA+":\xff", "spam.repeat", 0),
			bans.ErrValue},
		{"a why that isn't a reason id", entry(bans.Key, keyA, "Spam!", 0), bans.ErrWhy},
		{"no why", entry(bans.Key, keyA, "", 0), bans.ErrWhy},
		{"a why too long", entry(bans.Key, keyA, strings.Repeat("a", 65), 0), bans.ErrWhy},
		{"no ticket", bans.Entry{Subject: bans.Key, Value: keyA, Why: "spam.repeat", At: day}, bans.ErrTicket},
		{"a ticket with a space", bans.Entry{Subject: bans.Key, Value: keyA, Why: "spam.repeat", Ticket: "T 1",
			At: day}, bans.ErrTicket},
		{"no at", bans.Entry{Subject: bans.Key, Value: keyA, Why: "spam.repeat", Ticket: "T-1"}, bans.ErrAt},
		{"an until before at", until(entry(bans.Key, keyA, "spam.repeat", time.Hour), 0), bans.ErrUntil},
		{"an until at at", until(entry(bans.Key, keyA, "spam.repeat", time.Hour), time.Hour), bans.ErrUntil},
		{"a lift with an until", until(lift(bans.Key, keyA, 0), time.Hour), bans.ErrUntil},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			data, err := bans.Parse(nil).Append(entry(bans.Key, keyB, "spam.repeat", 0), test.entry)
			if !errors.Is(err, test.want) || data != nil {
				t.Errorf("Append: %q, %v; want %v", data, err, test.want)
			}
			if err != nil && strings.Contains(err.Error(), test.entry.Value) {
				t.Errorf("the error %q repeats the value", err)
			}
		})
	}
}

// TestAReasonIDAndATicketAreNamesOtherPartsShare: a reason id is 1 to 64 lowercase letters, digits, "." and "-", as a
// refusal's rule is, and a ticket's name 1 to 64 letters, digits, ".", "_" and "-", so the parts that name a reason or
// a ticket beside the ban list name them as its entries do.
func TestAReasonIDAndATicketAreNamesOtherPartsShare(t *testing.T) {
	tests := []struct {
		text             string
		reasonID, ticket bool
	}{
		{"spam", true, true},
		{"safety.match-2", true, true},
		{strings.Repeat("a", 64), true, true},
		{"T-1", false, true},
		{"case_7", false, true},
		{"", false, false},
		{strings.Repeat("a", 65), false, false},
		{"a b", false, false},
		{"spam!", false, false},
		{"case\n", false, false},
		{"é", false, false},
	}
	for _, tc := range tests {
		t.Run(tc.text, func(t *testing.T) {
			if got := bans.IsReasonID(tc.text); got != tc.reasonID {
				t.Fatalf("IsReasonID(%q) = %t; want %t", tc.text, got, tc.reasonID)
			}
			if got := bans.IsTicket(tc.text); got != tc.ticket {
				t.Fatalf("IsTicket(%q) = %t; want %t", tc.text, got, tc.ticket)
			}
		})
	}
}
