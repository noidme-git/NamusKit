package executor_test

import (
	"context"
	"errors"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/executor"
	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// errUnavailable is a target that can't be reached for now.
var errUnavailable = errors.New("the service is unavailable")

// watchedClock is a ManualClock that tells the test of each wait the executor starts on it, so the test moves the
// clock on only once the executor is waiting, and sees how long each wait is.
type watchedClock struct {
	*testkit.ManualClock
	waits chan time.Duration
}

func newWatchedClock() watchedClock {
	return watchedClock{testkit.NewManualClock(start), make(chan time.Duration, 64)}
}

// After starts the wait, then tells the test of it, so the test's Advance never comes before the wait it moves on.
func (c watchedClock) After(d time.Duration) <-chan time.Time {
	fire := c.ManualClock.After(d)
	c.waits <- d
	return fire
}

// expectWait takes the next wait the executor started, checks how long it is, and moves the clock on to its end. It
// fails the test when the run returns, on ran, before it starts the wait.
func (c watchedClock) expectWait(t *testing.T, ran <-chan error, want time.Duration) {
	t.Helper()
	select {
	case got := <-c.waits:
		if got != want {
			t.Fatalf("waits %v, want %v", got, want)
		}
		c.Advance(want)
	case err := <-ran:
		t.Fatalf("Run returned (%v) before it waited %v", err, want)
	}
}

// expectEnd waits for what runs on ran, a Run or a Resume, to return, and gives its error. It fails the test when the
// executor starts a wait to try a step again first, as it would for a step that can't succeed, and then ends what
// runs with stop.
func (c watchedClock) expectEnd(t *testing.T, ran <-chan error, stop context.CancelFunc) error {
	t.Helper()
	select {
	case err := <-ran:
		return err
	case wait := <-c.waits:
		stop()
		t.Fatalf("the executor waits %v to try a step again, want it to end; stopped, it returned %v", wait, <-ran)
		return nil
	}
}

// lines is a log that keeps its lines.
type lines struct {
	lock sync.Mutex
	kept []string
}

func (l *lines) log(line string) {
	l.lock.Lock()
	defer l.lock.Unlock()
	l.kept = append(l.kept, line)
}

func (l *lines) all() []string {
	l.lock.Lock()
	defer l.lock.Unlock()
	return slices.Clone(l.kept)
}

// failingLabels fails a label step's first failures tries, and succeeds after.
func failingLabels(failures int) func(step plans.Step, before int) error {
	return func(step plans.Step, before int) error {
		if step.Kind == plans.KindLabel && before < failures {
			return errUnavailable
		}
		return nil
	}
}

func TestAFailedStepIsTriedAgainAfterWaitsThatGrow(t *testing.T) {
	cases := []struct {
		name    string
		backoff executor.Backoff
		waits   []time.Duration
	}{
		{"the default backoff: from a second, doubling", executor.Backoff{},
			[]time.Duration{time.Second, 2 * time.Second, 4 * time.Second}},
		{"waits that grow up to the longest and stay there",
			executor.Backoff{Initial: 2 * time.Second, Max: 5 * time.Second, Multiplier: 3},
			[]time.Duration{2 * time.Second, 5 * time.Second, 5 * time.Second, 5 * time.Second}},
		{"waits that don't grow", executor.Backoff{Initial: time.Minute, Max: time.Minute, Multiplier: 1},
			[]time.Duration{time.Minute, time.Minute}},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			clock := newWatchedClock()
			store := caseStore(t, clock.ManualClock)
			number := acknowledged(t, store, report("report-1"))
			steps := &runner{Answer: failingLabels(len(c.waits))}
			log := &lines{}
			e := open(t, t.TempDir(), clock.ManualClock, executor.Options{After: clock.After, Backoff: c.backoff,
				Log: log.log, Targets: executor.Targets{Cases: store, Runners: runners(steps)}})
			ran := make(chan error, 1)
			go func() { ran <- e.Run(context.Background(), decision("report-1")) }()
			for _, wait := range c.waits {
				clock.expectWait(t, ran, wait)
			}
			if err := <-ran; err != nil {
				t.Fatalf("Run: %v", err)
			}
			tries := len(c.waits) + 1
			want := append([]plans.Kind{plans.KindSeal}, slices.Repeat([]plans.Kind{plans.KindLabel}, tries)...)
			want = append(want, plans.KindNotifyAuthor, plans.KindNotifyReporter)
			if got := steps.kinds(); !equalKinds(got, want) {
				t.Errorf("the runners ran %v, want %v", got, want)
			}
			if got := states(t, store, number); !slices.Equal(got, decidedTrail) {
				t.Errorf("the case passed through %v, want %v", got, decidedTrail)
			}
			logged := log.all()
			if len(logged) != len(c.waits) {
				t.Errorf("logged %d lines, want one for each failure, %d: %q", len(logged), len(c.waits), logged)
			}
			for _, line := range logged {
				if !strings.Contains(line, "step 2 of 5 (label)") {
					t.Errorf("the line %q doesn't name the step by its place and kind", line)
				}
				for _, value := range []string{eventX, authorA, namespace, reason, ticketOf("report-1")} {
					if strings.Contains(line, value) {
						t.Errorf("the line %q names a value the plan gives", line)
					}
				}
			}
		})
	}
}

func TestARunWaitingToTryAgainStopsWithItsContextAndResumes(t *testing.T) {
	clock := newWatchedClock()
	store := caseStore(t, clock.ManualClock)
	number := acknowledged(t, store, report("report-1"))
	dir := t.TempDir()
	steps := &runner{Answer: failingLabels(1)}
	first := open(t, dir, clock.ManualClock, executor.Options{After: clock.After,
		Targets: executor.Targets{Cases: store, Runners: runners(steps)}})
	ctx, cancel := context.WithCancel(context.Background())
	ran := make(chan error, 1)
	go func() { ran <- first.Run(ctx, decision("report-1")) }()
	select {
	case <-clock.waits:
	case err := <-ran:
		t.Fatalf("Run returned (%v) before it waited to try again", err)
	}
	cancel()
	if err := <-ran; !errors.Is(err, context.Canceled) {
		t.Fatalf("Run, its context ended while it waited: %v", err)
	}
	if err := first.Resume(context.Background()); err != nil {
		t.Fatalf("Resume: %v", err)
	}
	want := []plans.Kind{plans.KindSeal, plans.KindLabel, plans.KindLabel, plans.KindNotifyAuthor,
		plans.KindNotifyReporter}
	if got := steps.kinds(); !equalKinds(got, want) {
		t.Errorf("the runners ran %v, want %v", got, want)
	}
	if got := states(t, store, number); !slices.Equal(got, decidedTrail) {
		t.Errorf("the case passed through %v, want %v", got, decidedTrail)
	}
}

func TestOpenRefusesABackoffItCantWaitBy(t *testing.T) {
	for name, backoff := range map[string]executor.Backoff{
		"no first wait":                    {Max: time.Second, Multiplier: 2},
		"a longest shorter than the first": {Initial: time.Minute, Max: time.Second, Multiplier: 2},
		"waits that shrink":                {Initial: time.Second, Max: time.Minute, Multiplier: 0.5},
	} {
		t.Run(name, func(t *testing.T) {
			_, err := executor.Open(executor.Options{Dir: t.TempDir(), Name: "runs", Backoff: backoff})
			if !errors.Is(err, executor.ErrOptions) {
				t.Errorf("Open: %v, want ErrOptions", err)
			}
		})
	}
}
