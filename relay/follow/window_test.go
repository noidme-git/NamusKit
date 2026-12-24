package follow_test

import (
	"errors"
	"testing"

	"github.com/noidme-git/NamusKit/relay/follow"
)

func TestTheWindowDropsDuplicatesAndHoldsItsCount(t *testing.T) {
	source := fake()
	r := run(t, source, kinds(note), follow.Options{Mode: follow.LiveOnly, Window: 3, Page: 3})
	r.waitFor(t, follow.Live)
	one, two := event(1, note, at(0)), event(2, note, at(0))
	source.Publish(one, two)
	source.Duplicate(one)
	source.Publish(event(3, note, at(0)), event(4, note, at(0)))
	source.Duplicate(two, one)
	source.Publish(event(5, note, at(0)))
	// The window holds three IDs: two, three and four, as two and then one come again.
	r.expect(t, 1, 2, 3, 4, 1, 5)
	r.stop(t)
}

func TestNewRefusesAWindowThatCantHoldAPage(t *testing.T) {
	tests := []struct {
		name string
		opts follow.Options
		want error
	}{
		{"a window below zero", follow.Options{Window: -1}, follow.ErrOptions},
		{"a window smaller than the default page", follow.Options{Window: follow.DefaultPage - 1}, follow.ErrOptions},
		{"a window smaller than the page", follow.Options{Window: 10, Page: 11}, follow.ErrOptions},
		{"a page larger than the default window", follow.Options{Page: follow.DefaultWindow + 1}, follow.ErrOptions},
		{"a window as large as the page", follow.Options{Window: 10, Page: 10}, nil},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if _, err := follow.New(fake(), kinds(note), test.opts); !errors.Is(err, test.want) {
				t.Errorf("New returned %v, want %v", err, test.want)
			}
		})
	}
}
