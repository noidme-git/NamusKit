package follow_test

import (
	"errors"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/follow/followtest"
	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// day is a day in seconds, as created_at counts.
const day = 24 * 60 * 60

// points opens the journal of resume points in dir, which closes when the test ends.
func points(t *testing.T, dir string) *journal.Journal[follow.ResumePoint] {
	t.Helper()
	j, err := journal.Open[follow.ResumePoint](journal.Options{Dir: dir, Name: "follow", Random: testkit.Random("resume")})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { j.Close() })
	return j
}

// saved gives the created_at of the last point j holds, or -1 when it holds none.
func saved(t *testing.T, j *journal.Journal[follow.ResumePoint]) int64 {
	t.Helper()
	last := int64(-1)
	if err := j.Replay(func(p follow.ResumePoint) error { last = p.CreatedAt; return nil }); err != nil {
		t.Fatal(err)
	}
	return last
}

// sinces gives the since of each stored read source was asked for, with -1 for a read that gave none.
func sinces(requests []followtest.Request) []int64 {
	var got []int64
	for _, request := range requests {
		if request.Live {
			continue
		}
		if request.Filter.Since == nil {
			got = append(got, -1)
		} else {
			got = append(got, *request.Filter.Since)
		}
	}
	return got
}

func TestARestartMissesNoBackdatedWrap(t *testing.T) {
	tests := []struct {
		name   string
		margin time.Duration
		since  int64
		want   []int
	}{
		{"by the default margin, two days", 0, at(-day/2 - 2*day), []int{3, 2, 4}},
		{"by a margin of three days", 3 * 24 * time.Hour, at(-day/2 - 3*day), []int{3, 2, 4, 1}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			clock, dir := newWatchedClock(), testkit.TempDir(t, nil)
			source := fake(event(1, giftWrap, at(-3*day)), event(2, giftWrap, at(-day)))
			first := points(t, dir)
			r := run(t, source, kinds(giftWrap), follow.Options{Resume: first, Margin: test.margin, Clock: clock})
			r.waitFor(t, follow.Live)
			source.Publish(event(3, giftWrap, at(-day/2)))
			r.expect(t, 2, 1, 3)
			r.stop(t)
			first.Close()

			// While the follower is stopped, a wrap arrives backdated by almost two days.
			clock.Advance(time.Hour)
			source.Publish(event(4, giftWrap, at(30*60-2*day)))
			restarted := fake()
			restarted.Store(storedOn(t, source)...)
			r = run(t, restarted, kinds(giftWrap), follow.Options{Resume: points(t, dir), Margin: test.margin,
				Clock: clock})
			r.waitFor(t, follow.Live)
			r.expect(t, test.want...)
			if got := sinces(restarted.Requests())[0]; got != test.since {
				t.Errorf("the backfill read from %d, want %d", got, test.since)
			}
		})
	}
}

// storedOn gives the events source stores.
func storedOn(t *testing.T, source *followtest.Source) []nostr.Event {
	t.Helper()
	events, err := source.Events(t.Context(), nostr.Filter{}, false)
	if err != nil {
		t.Fatal(err)
	}
	var stored []nostr.Event
	for e, err := range events {
		if err != nil {
			t.Fatal(err)
		}
		stored = append(stored, e)
	}
	return stored
}

// backfilled runs follower, which backfills only, until it returns, and gives the events it handed on.
func backfilled(t *testing.T, follower *follow.Follower) []int {
	t.Helper()
	var handed []string
	if err := follower.Run(t.Context(), func(e nostr.Event) error {
		handed = append(handed, e.ID)
		return nil
	}); err != nil {
		t.Fatalf("Run returned %v once it had backfilled, want nil", err)
	}
	return numbers(handed)
}

func TestASecondRunCarriesOnFromWhereTheFirstEnded(t *testing.T) {
	for _, test := range []struct {
		name    string
		journal bool
	}{
		{name: "with no journal"},
		{name: "with a journal", journal: true},
	} {
		t.Run(test.name, func(t *testing.T) {
			source := fake(event(1, note, at(-5*day)), event(2, note, at(-4*day)), event(3, note, at(-100)))
			opts := follow.Options{Mode: follow.BackfillOnly, Clock: newWatchedClock()}
			if test.journal {
				opts.Resume = points(t, testkit.TempDir(t, nil))
			}
			follower, err := follow.New(source, kinds(note), opts)
			if err != nil {
				t.Fatal(err)
			}
			if got := backfilled(t, follower); !slices.Equal(got, []int{3, 2, 1}) {
				t.Fatalf("the first Run handed on %v, want [3 2 1]", got)
			}
			// Between the runs a note arrives, and one backdated a day, within the margin.
			source.Store(event(4, note, at(-50)), event(5, note, at(-day)))
			before := len(sinces(source.Requests()))
			if got := backfilled(t, follower); !slices.Equal(got, []int{4, 5}) {
				t.Errorf("the second Run handed on %v, want [4 5]: what came since the first, as its window drops 3",
					got)
			}
			if got, want := sinces(source.Requests())[before], at(-100-2*day); got != want {
				t.Errorf("the second Run read from %d, want %d: the point less the margin", got, want)
			}
			fresh, err := follow.New(source, kinds(note), follow.Options{Mode: follow.BackfillOnly,
				Clock: newWatchedClock()})
			if err != nil {
				t.Fatal(err)
			}
			if got := backfilled(t, fresh); !slices.Equal(got, []int{4, 3, 5, 2, 1}) {
				t.Errorf("a new follower with no journal handed on %v, want every stored event", got)
			}
		})
	}
}

func TestADateAheadOfTheClockDoesntMoveThePointPastIt(t *testing.T) {
	clock, dir := newWatchedClock(), testkit.TempDir(t, nil)
	source := fake()
	first := points(t, dir)
	r := run(t, source, kinds(giftWrap), follow.Options{Resume: first, Clock: clock})
	r.waitFor(t, follow.Live)
	source.Publish(event(1, giftWrap, at(day)))
	r.expect(t, 1)
	r.stop(t)
	if got := saved(t, first); got != at(0) {
		t.Errorf("saved %d, want the clock's %d", got, at(0))
	}
	first.Close()

	clock.Advance(time.Hour)
	source.Publish(event(2, giftWrap, at(-day-day/2)))
	r = run(t, source, kinds(giftWrap), follow.Options{Resume: points(t, dir), Mode: follow.BackfillOnly,
		Clock: clock})
	r.expect(t, 1, 2)
}

func TestAnEventDatedAheadMovesThePointOnlyToWhenItArrived(t *testing.T) {
	clock, dir := newWatchedClock(), testkit.TempDir(t, nil)
	source := fake()
	resume := points(t, dir)
	r := runGated(t, source, kinds(giftWrap), follow.Options{Resume: resume, Clock: clock})
	r.waitFor(t, follow.Live)
	// While handle holds the first event, one dated a day ahead arrives, and waits in the queue for an hour.
	source.Publish(event(1, giftWrap, at(-10)), event(2, giftWrap, at(day)))
	source.Flush()
	clock.Advance(time.Hour)
	r.open()
	r.expect(t, 1, 2)
	r.stop(t)
	if got := saved(t, resume); got != at(0) {
		t.Errorf("saved %d, want %d: when the event arrived, not when it was handed on", got, at(0))
	}
}

func TestAPointAnotherFilterSavedIsIgnored(t *testing.T) {
	dir := testkit.TempDir(t, nil)
	source := fake(event(1, note, at(-day)), event(2, giftWrap, at(-2*day)))
	first := points(t, dir)
	r := run(t, source, kinds(note, giftWrap), follow.Options{Resume: first, Mode: follow.BackfillOnly})
	if err := r.wait(); err != nil {
		t.Fatal(err)
	}
	first.Close()
	tests := []struct {
		name   string
		filter nostr.Filter
		since  int64
	}{
		{"the same kinds in another order", kinds(giftWrap, note), at(-3 * day)},
		{"other kinds", kinds(giftWrap), -1},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			resume, again := points(t, dir), fake()
			var log lines
			r := run(t, again, test.filter, follow.Options{Resume: resume, Mode: follow.BackfillOnly, Log: log.log})
			if err := r.wait(); err != nil {
				t.Fatal(err)
			}
			resume.Close()
			if got := sinces(again.Requests())[0]; got != test.since {
				t.Errorf("the backfill read from %d, want %d", got, test.since)
			}
			if ignored := log.holds("another filter"); ignored != (test.since == -1) {
				t.Errorf("logged %q", log.got)
			}
		})
	}
}

func TestWhileLiveThePointIsSavedAtMostOnceAMinute(t *testing.T) {
	clock, dir := newWatchedClock(), testkit.TempDir(t, nil)
	source := fake(event(1, note, at(-600)))
	resume := points(t, dir)
	r := run(t, source, kinds(note), follow.Options{Resume: resume, Clock: clock})
	r.waitFor(t, follow.Live)
	r.expect(t, 1)
	if got := saved(t, resume); got != at(-600) {
		t.Fatalf("saved %d once the backfill ended, want %d", got, at(-600))
	}
	source.Publish(event(2, note, at(-10)))
	r.expect(t, 2)
	clock.Advance(61 * time.Second)
	source.Publish(event(3, note, at(50)), event(4, note, at(60)))
	r.expect(t, 3, 4)
	if got := saved(t, resume); got != at(50) {
		t.Errorf("saved %d, want %d: the point after a minute, and not again within the next", got, at(50))
	}
	r.stop(t)
	if got := saved(t, resume); got != at(60) {
		t.Errorf("saved %d as Run returned, want %d", got, at(60))
	}
}

func TestAFailedSaveIsTriedAgainOnlyAMinuteLater(t *testing.T) {
	clock, dir := newWatchedClock(), testkit.TempDir(t, nil)
	source := fake()
	resume := points(t, dir)
	var log lines
	r := run(t, source, kinds(note), follow.Options{Resume: resume, Clock: clock, Log: log.log})
	r.waitFor(t, follow.Live)
	resume.Close() // every save from here on fails
	source.Publish(event(1, note, at(-30)), event(2, note, at(-20)), event(3, note, at(-10)))
	r.expect(t, 1, 2, 3)
	clock.Advance(61 * time.Second)
	source.Publish(event(4, note, at(0)))
	r.expect(t, 4)
	r.stop(t)
	// One for the first event, one a minute on, and one as Run returns.
	if got := log.count("wasn't saved"); got != 3 {
		t.Errorf("logged %d failed saves, want 3: %q", got, log.got)
	}
}

func TestNewRefusesAResumePointItCantUse(t *testing.T) {
	resume := points(t, testkit.TempDir(t, nil))
	tests := []struct {
		name string
		opts follow.Options
	}{
		{"for a follower that reads live only", follow.Options{Resume: resume, Mode: follow.LiveOnly}},
		{"with a margin below zero", follow.Options{Resume: resume, Margin: -time.Second}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if _, err := follow.New(fake(), kinds(note), test.opts); !errors.Is(err, follow.ErrOptions) {
				t.Errorf("New returned %v, want ErrOptions", err)
			}
		})
	}
	resume.Close()
	if _, err := follow.New(fake(), kinds(note), follow.Options{Resume: resume}); !errors.Is(err, journal.ErrClosed) {
		t.Errorf("New returned %v for a journal it can't read, want its error", err)
	}
}

// TestAFollowerSaysWhereItResumesFrom: a follower made from a journal says the resume point it read there, the latest
// created_at a follower of its filter handed on before it, which a service beside the relay counts what's new from;
// it keeps saying the point it was made with, however far its runs move it. One whose journal holds no point, or one
// for another filter, and one with no journal, say none.
func TestAFollowerSaysWhereItResumesFrom(t *testing.T) {
	dir := testkit.TempDir(t, nil)
	source := fake(event(1, note, at(-day)), event(2, note, at(-2*day)))
	made := func(filter nostr.Filter, resume *journal.Journal[follow.ResumePoint]) *follow.Follower {
		t.Helper()
		follower, err := follow.New(source, filter, follow.Options{Resume: resume, Mode: follow.BackfillOnly,
			Clock: newWatchedClock()})
		if err != nil {
			t.Fatal(err)
		}
		return follower
	}
	first := points(t, dir)
	follower := made(kinds(note), first)
	if point, found := follower.ResumesFrom(); found {
		t.Errorf("a follower whose journal holds no point resumes from %d", point)
	}
	backfilled(t, follower)
	if point, found := follower.ResumesFrom(); found {
		t.Errorf("once its run moved the point, the follower says it resumes from %d, want the none it was made with",
			point)
	}
	first.Close()

	again := points(t, dir)
	if point, found := made(kinds(note), again).ResumesFrom(); !found || point != at(-day) {
		t.Errorf("a follower made again resumes from %d (%t), want the point the first saved, %d", point, found,
			at(-day))
	}
	if point, found := made(kinds(giftWrap), again).ResumesFrom(); found {
		t.Errorf("a follower of another filter resumes from %d, a point it never read to", point)
	}
	again.Close()
	if point, found := made(kinds(note), nil).ResumesFrom(); found {
		t.Errorf("a follower with no journal resumes from %d", point)
	}
}
