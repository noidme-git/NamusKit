package shape_test

import (
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

// dates is a dates rule with two windows: three days back and fifteen minutes ahead for two kinds, and a minute
// either way, in words of its own, for a kind of signal that's sent as it's made.
const dates = `{"rule": "dates", "options": {"windows": [
	{"kinds": [1059, 5], "past": "3d", "ahead": "15m"},
	{"kinds": [21059], "past": "60s", "ahead": "60s",
	 "words": {"past": "a signal dated too long ago", "ahead": "a signal dated ahead of now"}}
]}}`

func TestDatesTakesAnEventDatedWithinItsKindsWindow(t *testing.T) {
	const day = 24 * 60 * 60
	tests := []struct {
		name  string
		refs  bool
		kind  nostr.Kind
		at    int64 // the event's date, in seconds after now
		wants string
	}{
		{"a second past the window's start", true, 1059, -3*day - 1,
			"invalid: dated too far in the past [dates.past]"},
		{"at the window's start", true, 1059, -3 * day, ""},
		{"a second after the window's start", true, 1059, -3*day + 1, ""},
		{"now", true, 5, 0, ""},
		{"a second before the window's end", true, 5, 15*60 - 1, ""},
		{"at the window's end", true, 5, 15 * 60, ""},
		{"a second past the window's end", true, 5, 15*60 + 1,
			"invalid: dated too far in the future [dates.ahead]"},
		{"a second past the start of a window of its own, in its words", true, 21059, -61,
			"invalid: a signal dated too long ago [dates.past]"},
		{"at the start of a window of its own", true, 21059, -60, ""},
		{"a second after the start of a window of its own", true, 21059, -59, ""},
		{"a second before the end of a window of its own", true, 21059, 59, ""},
		{"at the end of a window of its own", true, 21059, 60, ""},
		{"a second past the end of a window of its own", true, 21059, 61,
			"invalid: a signal dated ahead of now [dates.ahead]"},
		{"too old, without rule references", false, 1059, -3*day - 1, "invalid: dated too far in the past"},
		{"too far ahead, without rule references", false, 21059, 61, "invalid: a signal dated ahead of now"},
		{"a kind no window lists, a year back", true, 1, -365 * day, ""},
		{"dated 1970", true, 1059, -now.Unix(), "invalid: dated too far in the past [dates.past]"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			c := built(t, test.refs, dates)
			event := nostr.Event{CreatedAt: now.Unix() + test.at, Kind: test.kind, Content: "hello"}
			if got := answer(c, event, now); got != test.wants {
				t.Errorf("answered %q, want %q", got, test.wants)
			}
		})
	}
}

func TestDatesReadsNowInWholeSeconds(t *testing.T) {
	c := built(t, true, dates)
	late := now.Add(999 * time.Millisecond) // within the same second as now
	tests := []struct {
		name  string
		at    int64
		wants string
	}{
		{"at the window's start, by now's whole second", -3 * 24 * 60 * 60, ""},
		{"a second past the window's end, by now's whole second", 15*60 + 1,
			"invalid: dated too far in the future [dates.ahead]"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			event := nostr.Event{CreatedAt: now.Unix() + test.at, Kind: 1059, Content: "hello"}
			if got := answer(c, event, late); got != test.wants {
				t.Errorf("answered %q, want %q", got, test.wants)
			}
		})
	}
}

func TestDatesRefusesOptions(t *testing.T) {
	tests := []struct {
		name  string
		rule  string
		wants []string
	}{
		{"no windows", `{"rule": "dates", "options": {"windows": []}}`,
			[]string{"$.rules[0].options.windows: no windows"}},
		{"a window with no kinds, and none of its durations",
			`{"rule": "dates", "options": {"windows": [{"kinds": []}]}}`, []string{
				"$.rules[0].options.windows[0].kinds: no kinds",
				"$.rules[0].options.windows[0].past: no duration",
				"$.rules[0].options.windows[0].ahead: no duration",
			}},
		{"a kind in two windows", `{"rule": "dates", "options": {"windows": [
			{"kinds": [1, 2], "past": "1d", "ahead": "1m"}, {"kinds": [3, 2], "past": "1m", "ahead": "1m"}]}}`,
			[]string{"$.rules[0].options.windows[1].kinds[1]: a kind the rule lists twice"}},
		{"a duration that isn't one", `{"rule": "dates", "options": {"windows": [
			{"kinds": [1], "past": "3 days", "ahead": "1m"}]}}`,
			[]string{"$.rules[0].options.windows[0].past: not a duration: a whole number and s, m, h or d"}},
		{"words a client can't read", `{"rule": "dates", "options": {"windows": [
			{"kinds": [1], "past": "1d", "ahead": "1m", "words": {"ahead": "too far [ahead]"}}]}}`,
			[]string{"$.rules[0].options.windows[0].words.ahead: " +
				"words that aren't one line a client reads as a reason's"}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			checkRefusals(t, nil, test.wants, test.rule)
		})
	}
}
