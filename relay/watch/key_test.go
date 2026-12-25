package watch_test

import (
	"errors"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/watch"
)

func TestKeyCheck(t *testing.T) {
	owner := strings.Repeat("0f", 32)
	tests := []struct {
		name     string
		key      watch.Key
		accepted bool
	}{
		{"an owner and an ID", watch.Key{Owner: owner, ID: "bikes"}, true},
		{"an ID of one byte", watch.Key{Owner: owner, ID: "1"}, true},
		{"an ID of 128 bytes", watch.Key{Owner: owner, ID: strings.Repeat("é", 64)}, true},
		{"an ID of any text", watch.Key{Owner: owner, ID: "saved/search 1 ✓"}, true},
		{"no owner", watch.Key{ID: "bikes"}, false},
		{"an owner in uppercase", watch.Key{Owner: strings.ToUpper(owner), ID: "bikes"}, false},
		{"an owner of 63 digits", watch.Key{Owner: owner[:63], ID: "bikes"}, false},
		{"an owner of 65 digits", watch.Key{Owner: owner + "0", ID: "bikes"}, false},
		{"an owner that isn't hex", watch.Key{Owner: strings.Repeat("g", 64), ID: "bikes"}, false},
		{"no ID", watch.Key{Owner: owner}, false},
		{"an ID of 129 bytes", watch.Key{Owner: owner, ID: strings.Repeat("a", 129)}, false},
		{"an ID that isn't UTF-8", watch.Key{Owner: owner, ID: "bikes\xff"}, false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			err := test.key.Check()
			switch {
			case test.accepted && err != nil:
				t.Errorf("Check() = %v, want nil", err)
			case !test.accepted && !errors.Is(err, watch.ErrKey):
				t.Errorf("Check() = %v, want ErrKey", err)
			}
		})
	}
}

// TestAnAlertNamesItsWatchByADigestOfItsID: an alert names its watch by the first 16 bytes of the SHA-256 of the
// watch's ID, in base64url without padding, whatever the ID holds; the digests here were worked out apart from the
// package, from the definition. Each is an ID value the push format takes: 1 to 64 ASCII letters, digits, "-" and "_".
func TestAnAlertNamesItsWatchByADigestOfItsID(t *testing.T) {
	const idValueBytes = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_"
	tests := []struct {
		id   string
		want string
	}{
		{"lamps", "3-C4H2gJqFqDdhensaEOPg"},
		{"saved search: été — café", "n2_wfXWrDXkb2MWYDmg-jw"},
		{strings.Repeat("x", watch.MaxIDBytes), "JNobgdCxbfZCju5zxp_LKg"},
	}
	for _, test := range tests {
		got := watch.AlertID(test.id)
		if got != test.want {
			t.Errorf("the alert ID of %q is %q, want %q", test.id, got, test.want)
		}
		if len(got) < 1 || len(got) > 64 || strings.Trim(got, idValueBytes) != "" {
			t.Errorf("the alert ID %q isn't an ID value the push format takes", got)
		}
	}
}
