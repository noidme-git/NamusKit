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
