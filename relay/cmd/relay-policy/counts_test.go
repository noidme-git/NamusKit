package main

import (
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/counts"
)

func TestTheProgramLogsItsCountsEachHourOnTheRequestsClock(t *testing.T) {
	// A second dates rule, for listings, whose ID can't name a counter, so its refusals count with other rules'.
	listingDates := `{"rule": "dates", "options": {"id": "listing--dates", "windows": [{"kinds": [30402], "past": "1d",
		"ahead": "15m"}]}}`
	p := startPolicy(t, policyFlags(t, profileJSON("", kindsRule, datesRule, listingDates, holdRule))...)
	first := note(t, "alice", clockAt(10, 0, 0), "the first")
	reaction := signedEvent(t, "alice", 7, clockAt(10, 10, 0), nil, "+")
	old := note(t, "alice", clockAt(8, 0, 0), "made two hours before")
	oldListing := signedEvent(t, "alice", 30402, clockAt(10, 25, 0).Add(-48*time.Hour), [][]string{{"d", "bike"}},
		"made two days before")
	inTheArea := signedEvent(t, "alice", 1, clockAt(10, 30, 0), [][]string{{"g", "u4pruyd"}}, "in the held area")
	other := strings.Replace(newRequest(t, first, clockAt(10, 40, 0), homeAddress), `"type":"new"`,
		`"type":"lookup"`, 1)
	last := note(t, "alice", clockAt(10, 59, 59), "the last of the first hour")
	next := note(t, "alice", clockAt(11, 0, 0), "the first of the second hour")
	later := signedEvent(t, "alice", 7, clockAt(13, 30, 0), nil, "+")
	talk(t, p, []exchange{
		{"10:00, accepted", newRequest(t, first, clockAt(10, 0, 0), homeAddress), accepted(first)},
		{"10:10, refused by the kinds rule", newRequest(t, reaction, clockAt(10, 10, 0), homeAddress),
			refused(reaction, "blocked: kind 7 is not accepted by this relay")},
		{"10:20, refused by the dates rule", newRequest(t, old, clockAt(10, 20, 0), homeAddress),
			refused(old, "invalid: dated too far in the past")},
		{"10:25, refused by the listings' dates rule", newRequest(t, oldListing, clockAt(10, 25, 0), homeAddress),
			refused(oldListing, "invalid: dated too far in the past")},
		{"10:30, held", newRequest(t, inTheArea, clockAt(10, 30, 0), homeAddress),
			refused(inTheArea, "restricted: held for review [hold.area]")},
		{"a line the program can't read", "a line of text", failure("")},
		{"a request of another type", other, failure(first.ID)},
		{"10:59:59, accepted", newRequest(t, last, clockAt(10, 59, 59), homeAddress), accepted(last)},
		{"11:00, which ends the first hour, accepted in the second", newRequest(t, next, clockAt(11, 0, 0),
			homeAddress), accepted(next)},
		// Two and a half hours on, the counts wake late: one line covers the time since 11:00 and gives its length, and
		// the refusal counts in the next, which the program ends in, so it isn't written.
		{"13:30, refused after the line for the time since 11:00", newRequest(t, later, clockAt(13, 30, 0),
			homeAddress), refused(later, "blocked: kind 7 is not accepted by this relay")},
	})
	log, status := p.end()
	want := "relay-policy seconds=3600 accepted=2 held=1 refused.kinds=1 refused.dates=1 refused.hold=0" +
		" refused.other_rules=1 errors=2\n" +
		"relay-policy seconds=9000 accepted=1 held=0 refused.kinds=0 refused.dates=0 refused.hold=0" +
		" refused.other_rules=0 errors=0\n"
	if status != 0 || log != want {
		t.Errorf("the program ended with status %d and the log\n%s\nwant 0 and\n%s", status, log, want)
	}
}

func TestCountNamesGiveEachRuleThatCanNameACounterItsOwn(t *testing.T) {
	many := make([]string, counts.MaxNames)
	for index := range many {
		many[index] = "rule" + strconv.Itoa(index)
	}
	for _, each := range []struct {
		name    string
		ids     []string
		counted []string // the IDs of the rules given counters of their own, in order
	}{
		{"rules whose IDs name counters", []string{"kinds", "dates"}, []string{"kinds", "dates"}},
		{"a rule named other", []string{"other", "kinds"}, []string{"other", "kinds"}},
		{"IDs that can't name a counter", []string{"kinds..strict", "-", "dates.", strings.Repeat("a", 41),
			strings.Repeat("a", 40)}, []string{strings.Repeat("a", 40)}},
		{"more rules than a line holds counters for", many, many[:counts.MaxNames-4]},
	} {
		t.Run(each.name, func(t *testing.T) {
			names, refused := countNames(each.ids)
			want := []string{countAccepted, countHeld}
			for _, id := range each.counted {
				want = append(want, "refused."+id)
			}
			want = append(want, countRefusedOther, countErrors)
			if !slices.Equal(names, want) {
				t.Errorf("countNames(%q) gave the names %q, want %q", each.ids, names, want)
			}
			for _, id := range each.ids {
				if name, counted := refused[id]; counted != slices.Contains(each.counted, id) ||
					counted && name != "refused."+id {
					t.Errorf("the rule %q counts its refusals under %q, counted %v", id, name, counted)
				}
			}
			if _, err := counts.New("relay-policy", names, nil, func(string) {}); err != nil {
				t.Errorf("counts.New refuses the names: %v", err)
			}
		})
	}
}
