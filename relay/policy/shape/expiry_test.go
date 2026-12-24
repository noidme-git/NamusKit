package shape_test

import (
	"strconv"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

// expiry is an expiry rule with two windows: a listing must expire from a day to thirty days ahead, and a signal that
// lives seconds may expire within five minutes.
const expiry = `{"rule": "expiry", "options": {"windows": [
	{"kinds": [30402], "required": true, "min": "1d", "max": "30d"},
	{"kinds": [21059], "max": "5m", "words": {"ahead": "a signal lives five minutes at most"}}
]}}`

// expiring is an event of kind that gives each of dates, in seconds after now, as an expiration tag.
func expiring(kind nostr.Kind, dates ...int64) nostr.Event {
	tags := [][]string{}
	for _, date := range dates {
		tags = append(tags, []string{"expiration", strconv.FormatInt(now.Unix()+date, 10)})
	}
	return nostr.Event{CreatedAt: now.Unix(), Kind: kind, Tags: tags, Content: "a listing"}
}

func TestExpiryTakesAnExpirationWithinItsKindsWindow(t *testing.T) {
	const day = 24 * 60 * 60
	c := built(t, true, expiry)
	tests := []struct {
		name  string
		event nostr.Event
		wants string
	}{
		{"none, where one is required", expiring(30402),
			"invalid: an expiration is required [expiry.missing@expiration]"},
		{"one with no value, where one is required",
			nostr.Event{CreatedAt: now.Unix(), Kind: 30402, Tags: [][]string{{"expiration"}}},
			"invalid: an expiration is required [expiry.missing@expiration]"},
		{"a second before now", expiring(30402, -1), "invalid: already expired [expiry.past@expiration]"},
		{"now", expiring(30402, 0), "invalid: already expired [expiry.past@expiration]"},
		{"at the least ahead", expiring(30402, day), "invalid: expires too soon [expiry.soon@expiration]"},
		{"a second past the least ahead", expiring(30402, day+1), ""},
		{"at the most ahead", expiring(30402, 30*day), ""},
		{"a second past the most ahead", expiring(30402, 30*day+1),
			"invalid: expires too far ahead [expiry.ahead@expiration]"},
		{"two of them", expiring(30402, 2*day, 3*day),
			"invalid: the expiration isn't one date [expiry.malformed@expiration]"},
		{"a word for a date",
			nostr.Event{CreatedAt: now.Unix(), Kind: 30402, Tags: [][]string{{"expiration", "tomorrow"}}},
			"invalid: the expiration isn't one date [expiry.malformed@expiration]"},
		{"a date with a leading zero",
			nostr.Event{CreatedAt: now.Unix(), Kind: 30402,
				Tags: [][]string{{"expiration", "0" + strconv.FormatInt(now.Unix()+2*day, 10)}}},
			"invalid: the expiration isn't one date [expiry.malformed@expiration]"},
		{"none, where none is required", expiring(21059), ""},
		{"a second ahead, where none is required", expiring(21059, 1), ""},
		{"now, where none is required", expiring(21059, 0), "invalid: already expired [expiry.past@expiration]"},
		{"at the most ahead, where none is required", expiring(21059, 300), ""},
		{"a second past the most ahead, in the window's words", expiring(21059, 301),
			"invalid: a signal lives five minutes at most [expiry.ahead@expiration]"},
		{"a kind no window lists, long expired", expiring(1, -365*day), ""},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := answer(c, test.event, now); got != test.wants {
				t.Errorf("answered %q, want %q", got, test.wants)
			}
		})
	}
}

func TestExpiryMeasuresARenewalFromWhenItComes(t *testing.T) {
	// A listing posted at now expires thirty days later. Its renewal, a new version of it, comes 25 days on: its
	// window runs from then, so it may expire up to 55 days after the first version was posted.
	const day = 24 * 60 * 60
	c := built(t, true, expiry)
	renewal := now.Add(25 * day * time.Second)
	tests := []struct {
		name  string
		event nostr.Event
		at    time.Time
		wants string
	}{
		{"the first version", expiring(30402, 30*day), now, ""},
		{"the renewal, thirty days from when it comes", expiring(30402, 55*day), renewal, ""},
		{"the renewal, decided as though it came with the first", expiring(30402, 55*day), now,
			"invalid: expires too far ahead [expiry.ahead@expiration]"},
		{"a renewal that keeps the first expiration, five days on", expiring(30402, 30*day), renewal, ""},
		{"a renewal past the most ahead of when it comes", expiring(30402, 55*day+1), renewal,
			"invalid: expires too far ahead [expiry.ahead@expiration]"},
		{"a renewal that keeps an expiration a day away", expiring(30402, 26*day), renewal,
			"invalid: expires too soon [expiry.soon@expiration]"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := answer(c, test.event, test.at); got != test.wants {
				t.Errorf("answered %q, want %q", got, test.wants)
			}
		})
	}
}

func TestExpiryRefusesOptions(t *testing.T) {
	tests := []struct {
		name  string
		rule  string
		wants []string
	}{
		{"no windows", `{"rule": "expiry", "options": {"windows": []}}`,
			[]string{"$.rules[0].options.windows: no windows"}},
		{"a max at its min, and one at no time ahead", `{"rule": "expiry", "options": {"windows": [
			{"kinds": [1], "min": "1d", "max": "1d"}, {"kinds": [2], "max": "0s"}]}}`, []string{
			"$.rules[0].options.windows[0].max: a max that isn't after its min",
			"$.rules[0].options.windows[1].max: a max that isn't after its min",
		}},
		{"a window with no kinds, and a kind in two windows", `{"rule": "expiry", "options": {"windows": [
			{"kinds": []}, {"kinds": [1]}, {"kinds": [1]}]}}`, []string{
			"$.rules[0].options.windows[0].kinds: no kinds",
			"$.rules[0].options.windows[2].kinds[0]: a kind the rule lists twice",
		}},
		{"a duration that isn't one", `{"rule": "expiry", "options": {"windows": [{"kinds": [1], "max": "1 month"}]}}`,
			[]string{"$.rules[0].options.windows[0].max: not a duration: a whole number and s, m, h or d"}},
		{"words a client can't read", `{"rule": "expiry", "options": {"windows": [
			{"kinds": [1], "words": {"soon": "soon [expiry.soon]"}}]}}`,
			[]string{"$.rules[0].options.windows[0].words.soon: " +
				"words that aren't one line a client reads as a reason's"}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			checkRefusals(t, nil, test.wants, test.rule)
		})
	}
}
