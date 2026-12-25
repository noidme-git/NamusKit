package nostr_test

import (
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

func TestTagValues(t *testing.T) {
	event := nostr.Event{Tags: [][]string{
		{"e", "first"}, {"p", "someone"}, {"e", "second", "a relay"}, {"e"}, {"E", "capital"}, {"e", ""},
	}}
	tests := []struct {
		name string
		tag  string
		want []string
	}{
		{"each first value, in order, skipping a tag with only its name", "e", []string{"first", "second", ""}},
		{"one tag", "p", []string{"someone"}},
		{"names are case-sensitive", "E", []string{"capital"}},
		{"no tag of that name", "x", nil},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := event.TagValues(test.tag); !slices.Equal(got, test.want) {
				t.Errorf("TagValues(%q): got %q, want %q", test.tag, got, test.want)
			}
		})
	}
}

// NIP-40: one expiration tag, its value a date in decimal seconds.
func TestExpiration(t *testing.T) {
	event := func(tags ...[]string) nostr.Event { return nostr.Event{Tags: tags} }
	tests := []struct {
		name    string
		event   nostr.Event
		want    int64
		wantHas bool
		wantErr error
	}{
		{"a date", event([]string{"t", "x"}, []string{"expiration", "1700000000"}), 1700000000, true, nil},
		{"the earliest date", event([]string{"expiration", "0"}), 0, true, nil},
		{"the latest date, 2^53 − 1", event([]string{"expiration", "9007199254740991"}), 9007199254740991, true, nil},
		{"no expiration tag", event([]string{"t", "x"}), 0, false, nil},
		{"a tag with only its name, which gives no value", event([]string{"expiration"}), 0, false, nil},
		{"two dates", event([]string{"expiration", "1700000000"}, []string{"expiration", "1700000001"}), 0, false,
			nostr.BadExpiration},
		{"empty", event([]string{"expiration", ""}), 0, false, nostr.BadExpiration},
		{"a fraction", event([]string{"expiration", "1700000000.5"}), 0, false, nostr.BadExpiration},
		{"an exponent", event([]string{"expiration", "17e8"}), 0, false, nostr.BadExpiration},
		{"a sign", event([]string{"expiration", "+1700000000"}), 0, false, nostr.BadExpiration},
		{"below 0", event([]string{"expiration", "-1"}), 0, false, nostr.BadExpiration},
		{"a leading zero", event([]string{"expiration", "01700000000"}), 0, false, nostr.BadExpiration},
		{"a space", event([]string{"expiration", " 1700000000"}), 0, false, nostr.BadExpiration},
		{"2^53, past the latest date", event([]string{"expiration", "9007199254740992"}), 0, false,
			nostr.BadExpiration},
		{"past int64", event([]string{"expiration", "99999999999999999999"}), 0, false, nostr.BadExpiration},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, has, err := test.event.Expiration()
			if got != test.want || has != test.wantHas || err != test.wantErr {
				t.Errorf("Expiration: got %d, %v, %v; want %d, %v, %v", got, has, err, test.want, test.wantHas,
					test.wantErr)
			}
		})
	}
}
