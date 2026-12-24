package follow_test

import (
	"slices"
	"strings"
	"sync"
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

func TestASecondThatHoldsAWholePageIsLogged(t *testing.T) {
	source := fake(event(1, note, at(-100)), event(2, note, at(-100)), event(3, note, at(-100)),
		event(4, note, at(-200)))
	var log lines
	r := run(t, source, kinds(note), follow.Options{Mode: follow.BackfillOnly, Page: 2, Log: log.log})
	if err := r.wait(); err != nil {
		t.Fatal(err)
	}
	if got, want := r.distinct(), []int{1, 2, 4}; !slices.Equal(got, want) {
		t.Errorf("handed on %v, want %v", got, want)
	}
	if !log.holds("a second held a whole page") {
		t.Errorf("logged %q, want a line saying a second held a whole page", log.got)
	}
}
