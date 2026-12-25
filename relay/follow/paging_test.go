package follow_test

import (
	"context"
	"iter"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"testing"

	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/follow/followtest"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// distinct gives the numbers of the IDs handed on, each once, in the order they first came.
func (r *running) distinct() []int {
	var got []int
	for len(r.handled) > 0 {
		n := numbers([]string{(<-r.handled).ID})
		if !slices.Contains(got, n[0]) {
			got = append(got, n[0])
		}
	}
	return got
}

// untils gives the until of each stored read source was asked for, with -1 for a read that gave none.
func untils(requests []followtest.Request) []int64 {
	var got []int64
	for _, request := range requests {
		if request.Live {
			continue
		}
		if request.Filter.Until == nil {
			got = append(got, -1)
		} else {
			got = append(got, *request.Filter.Until)
		}
	}
	return got
}

// lines is a log the test reads back.
type lines struct {
	lock sync.Mutex
	got  []string
}

func (l *lines) log(line string) {
	l.lock.Lock()
	defer l.lock.Unlock()
	l.got = append(l.got, line)
}

func (l *lines) holds(text string) bool {
	l.lock.Lock()
	defer l.lock.Unlock()
	return slices.ContainsFunc(l.got, func(line string) bool { return strings.Contains(line, text) })
}

// count gives how many lines hold text.
func (l *lines) count(text string) int {
	l.lock.Lock()
	defer l.lock.Unlock()
	n := 0
	for _, line := range l.got {
		if strings.Contains(line, text) {
			n++
		}
	}
	return n
}

func TestEqualDatesAtAPageEdgeLoseNoEvent(t *testing.T) {
	since := at(-300)
	tests := []struct {
		name   string
		filter nostr.Filter
		want   []int
		untils []int64
	}{
		{"to the oldest", kinds(note), []int{5, 4, 2, 3, 1, 9}, []int64{-1, at(-200), at(-300), at(-400), at(-401)}},
		{"to the filter's since", nostr.Filter{Kinds: []nostr.Kind{note}, Since: &since}, []int{5, 4, 2, 3, 1},
			[]int64{-1, at(-200), at(-300)}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			source := fake(event(5, note, at(0)), event(4, note, at(-100)), event(3, note, at(-200)),
				event(2, note, at(-200)), event(1, note, at(-300)), event(9, note, at(-400)))
			r := run(t, source, test.filter, follow.Options{Mode: follow.BackfillOnly, Page: 3})
			if err := r.wait(); err != nil {
				t.Fatal(err)
			}
			if got := r.distinct(); !slices.Equal(got, test.want) {
				t.Errorf("handed on %v, want %v", got, test.want)
			}
			if got := untils(source.Requests()); !slices.Equal(got, test.untils) {
				t.Errorf("read until %v, want %v", got, test.untils)
			}
			for _, request := range source.Requests() {
				if request.Filter.Limit == nil || *request.Filter.Limit != 3 {
					t.Errorf("a read asked for %v events, want a page of 3", request.Filter.Limit)
				}
			}
		})
	}
}

// capped is a relay that gives at most cap events in a stored read, whatever the read's limit, as a relay caps its
// reads.
type capped struct {
	*followtest.Source
	cap int64
}

func (c capped) Events(ctx context.Context, f nostr.Filter, live bool) (iter.Seq2[nostr.Event, error], error) {
	if !live && (f.Limit == nil || *f.Limit > c.cap) {
		f.Limit = &c.cap
	}
	return c.Source.Events(ctx, f, live)
}

// wholeSeconds gives the second of each stored read source was asked for that read one second whole: its since and
// until that second, and no limit.
func wholeSeconds(requests []followtest.Request) []int64 {
	var got []int64
	for _, request := range requests {
		since, until := request.Filter.Since, request.Filter.Until
		if !request.Live && since != nil && until != nil && *since == *until && request.Filter.Limit == nil {
			got = append(got, *until)
		}
	}
	return got
}

func TestASecondThatHoldsAWholePageIsReadWhole(t *testing.T) {
	crowded := []nostr.Event{event(1, note, at(-100)), event(2, note, at(-100)), event(3, note, at(-100)),
		event(4, note, at(-200))}
	uncapped := fake(crowded...)
	scan, _ := scanSource(t, fakeScanScript{"events.json": storedFile(crowded...)}, []string{"scan"},
		follow.ScanOptions{})
	tests := []struct {
		name   string
		stored follow.Source
		want   []int
		cut    bool
	}{
		{"from a source with no cap", uncapped, []int{1, 2, 3, 4}, false},
		{"from a scan", scan, []int{1, 2, 3, 4}, false},
		{"from a relay that caps a read at the page, which is logged", capped{fake(crowded...), 2}, []int{1, 2, 4},
			true},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			var log lines
			r := run(t, fake(), kinds(note), follow.Options{Mode: follow.BackfillOnly, Stored: test.stored, Page: 2,
				Log: log.log})
			if err := r.wait(); err != nil {
				t.Fatal(err)
			}
			if got := r.distinct(); !slices.Equal(got, test.want) {
				t.Errorf("handed on %v, want %v", got, test.want)
			}
			if cut := log.holds("a second held a whole page"); cut != test.cut {
				t.Errorf("logged %q, want a line saying a second was cut short: %v", log.got, test.cut)
			}
		})
	}
	if got, want := wholeSeconds(uncapped.Requests()), []int64{at(-100)}; !slices.Equal(got, want) {
		t.Errorf("read whole the seconds %v, want %v", got, want)
	}
}

// openReads is a relay that counts its stored reads being ranged: those the follower hasn't let go yet.
type openReads struct {
	*followtest.Source
	open atomic.Int32
}

func (s *openReads) Events(ctx context.Context, f nostr.Filter, live bool) (iter.Seq2[nostr.Event, error], error) {
	events, err := s.Source.Events(ctx, f, live)
	if err != nil || live {
		return events, err
	}
	return func(yield func(nostr.Event, error) bool) {
		s.open.Add(1)
		defer s.open.Add(-1)
		for e, err := range events {
			if !yield(e, err) {
				return
			}
		}
	}, nil
}

func TestAFollowerTakesAPageWholeBeforeItHandsItsEventsOn(t *testing.T) {
	tests := []struct {
		name      string
		stored    []nostr.Event
		want      []int // the events handed on
		whileOpen []int // those handed on while their read was still being ranged
	}{
		{"pages of seconds apart", []nostr.Event{event(1, note, at(-500)), event(2, note, at(-400)),
			event(3, note, at(-300)), event(4, note, at(-200)), event(5, note, at(-100))}, []int{5, 4, 3, 2, 1}, nil},
		{"a second that holds a whole page, read again whole as it comes", []nostr.Event{event(1, note, at(-100)),
			event(2, note, at(-100)), event(3, note, at(-100)), event(4, note, at(-200))}, []int{1, 2, 3, 4},
			[]int{3}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			source := &openReads{Source: fake(test.stored...)}
			follower, err := follow.New(source, kinds(note), follow.Options{Mode: follow.BackfillOnly, Page: 2,
				Clock: newWatchedClock()})
			if err != nil {
				t.Fatal(err)
			}
			var handed, whileOpen []int
			err = follower.Run(t.Context(), func(e nostr.Event) error {
				n := numbers([]string{e.ID})[0]
				handed = append(handed, n)
				if source.open.Load() > 0 {
					whileOpen = append(whileOpen, n)
				}
				return nil
			})
			if err != nil {
				t.Fatalf("Run returned %v, want nil once it had backfilled", err)
			}
			if !slices.Equal(handed, test.want) {
				t.Errorf("handed on %v, want %v", handed, test.want)
			}
			if !slices.Equal(whileOpen, test.whileOpen) {
				t.Errorf("handed on %v while their read was open, want %v", whileOpen, test.whileOpen)
			}
		})
	}
}
