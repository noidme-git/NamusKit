package follow_test

import (
	"context"
	"errors"
	"iter"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

func TestStoredEventsInOrderThenLiveOnes(t *testing.T) {
	source := fake(event(1, note, at(-300)), event(2, note, at(-200)), event(3, note, at(-100)),
		event(9, giftWrap, at(-150)))
	r := run(t, source, kinds(note), follow.Options{})
	r.waitFor(t, follow.Live)
	source.Publish(event(4, note, at(0)), event(5, note, at(-50)), event(10, giftWrap, at(0)), event(6, note, at(1)))
	r.expect(t, 3, 2, 1, 4, 5, 6)
	r.stop(t)
}

func TestModes(t *testing.T) {
	t.Run("backfill only", func(t *testing.T) {
		source := fake(event(1, note, at(-300)), event(2, note, at(-200)))
		r := run(t, source, kinds(note), follow.Options{Mode: follow.BackfillOnly})
		r.expect(t, 2, 1)
		if err := r.wait(); err != nil {
			t.Errorf("Run returned %v once it had backfilled, want nil", err)
		}
	})
	t.Run("live only", func(t *testing.T) {
		source := fake(event(1, note, at(-300)))
		r := run(t, source, kinds(note), follow.Options{Mode: follow.LiveOnly})
		r.waitFor(t, follow.Live)
		source.Publish(event(2, note, at(-400)), event(3, note, at(0)))
		r.expect(t, 2, 3)
		r.stop(t)
	})
}

func TestRunStopsAtHandlesError(t *testing.T) {
	source := fake(event(1, note, at(-300)), event(2, note, at(-200)), event(3, note, at(-100)))
	follower, err := follow.New(source, kinds(note), follow.Options{Clock: newWatchedClock()})
	if err != nil {
		t.Fatal(err)
	}
	refused := errors.New("the store is full")
	var handled []string
	err = follower.Run(context.Background(), func(e nostr.Event) error {
		handled = append(handled, e.ID)
		if len(handled) == 2 {
			return refused
		}
		return nil
	})
	if !errors.Is(err, refused) {
		t.Errorf("Run returned %v, want handle's error", err)
	}
	if got, want := numbers(handled), []int{3, 2}; !slices.Equal(got, want) {
		t.Errorf("handed on %v, want %v", got, want)
	}
}

// loose is a source that gives the events it holds whatever the filter, as a broken relay might.
type loose []nostr.Event

func (l loose) Events(ctx context.Context, f nostr.Filter, live bool) (iter.Seq2[nostr.Event, error], error) {
	return func(yield func(nostr.Event, error) bool) {
		if live {
			<-ctx.Done()
			yield(nostr.Event{}, ctx.Err())
			return
		}
		for _, e := range l {
			if !yield(e, nil) {
				return
			}
		}
	}, nil
}

func TestOnlyEventsTheFilterMatchesAreHandedOn(t *testing.T) {
	since := at(-250)
	source := loose{event(1, note, at(-100)), event(2, giftWrap, at(-100)), event(3, note, at(-300))}
	r := run(t, source, nostr.Filter{Kinds: []nostr.Kind{note}, Since: &since}, follow.Options{Mode: follow.BackfillOnly})
	r.expect(t, 1)
	if err := r.wait(); err != nil {
		t.Fatal(err)
	}
	if len(r.handled) != 0 {
		t.Errorf("handed on %d events the filter doesn't match", len(r.handled))
	}
}

func TestNewRefuses(t *testing.T) {
	limit, search, until := int64(5), "words", at(0)
	source := fake()
	scan, err := follow.NewScanSource([]string{"/usr/local/bin/scan", "scan"}, follow.ScanOptions{MaxLine: 1024})
	if err != nil {
		t.Fatal(err)
	}
	tests := []struct {
		name   string
		source follow.Source
		filter nostr.Filter
		opts   follow.Options
		want   error
	}{
		{"no source", nil, kinds(note), follow.Options{}, follow.ErrNoSource},
		{"a filter's limit", source, nostr.Filter{Limit: &limit}, follow.Options{}, follow.ErrFilter},
		{"a filter's search", source, nostr.Filter{Search: &search}, follow.Options{}, follow.ErrFilter},
		{"an until, live", source, nostr.Filter{Until: &until}, follow.Options{}, follow.ErrFilter},
		{"an until, live only", source, nostr.Filter{Until: &until}, follow.Options{Mode: follow.LiveOnly},
			follow.ErrFilter},
		{"a kind out of range", source, kinds(70_000), follow.Options{}, follow.ErrFilter},
		{"a tag name of two letters", source, nostr.Filter{Tags: map[string][]string{"ab": {"x"}}}, follow.Options{},
			follow.ErrFilter},
		{"an ID that isn't hex", source, nostr.Filter{IDs: []string{"not an id"}}, follow.Options{}, follow.ErrFilter},
		{"an unknown mode", source, kinds(note), follow.Options{Mode: 7}, follow.ErrOptions},
		{"a queue below zero", source, kinds(note), follow.Options{Queue: -1}, follow.ErrOptions},
		{"a scan as the source of a follower that backfills, then reads live", scan, kinds(note), follow.Options{},
			follow.ErrOptions},
		{"a scan as the source of a follower that reads live only", scan, kinds(note),
			follow.Options{Mode: follow.LiveOnly}, follow.ErrOptions},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if _, err := follow.New(test.source, test.filter, test.opts); !errors.Is(err, test.want) {
				t.Errorf("New returned %v, want %v", err, test.want)
			}
		})
	}
	if _, err := follow.New(source, nostr.Filter{Until: &until}, follow.Options{Mode: follow.BackfillOnly}); err != nil {
		t.Errorf("New refused an until for a backfill only: %v", err)
	}
	if _, err := follow.New(scan, kinds(note), follow.Options{Mode: follow.BackfillOnly}); err != nil {
		t.Errorf("New refused a scan as the source of a follower that backfills only: %v", err)
	}
}

func TestRunRunsOnceAtATime(t *testing.T) {
	follower, err := follow.New(fake(event(1, note, at(0))), kinds(note), follow.Options{Clock: newWatchedClock()})
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	running := make(chan struct{})
	done := make(chan error, 1)
	go func() {
		done <- follower.Run(ctx, func(nostr.Event) error { close(running); return nil })
	}()
	<-running
	if err := follower.Run(ctx, func(nostr.Event) error { return nil }); !errors.Is(err, follow.ErrRunning) {
		t.Errorf("a second Run returned %v, want ErrRunning", err)
	}
	cancel()
	if err := <-done; !errors.Is(err, context.Canceled) {
		t.Fatalf("Run returned %v, want context.Canceled", err)
	}
	if err := follower.Run(ctx, func(nostr.Event) error { return nil }); !errors.Is(err, context.Canceled) {
		t.Errorf("a Run after the first returned returned %v, want context.Canceled", err)
	}
}
