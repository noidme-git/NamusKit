package executor_test

import (
	"context"
	"errors"
	"fmt"
	"path/filepath"
	"slices"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/banfile"
	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/control"
	"github.com/noidme-git/NamusKit/relay/executor"
	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// errGone is a runner's answer for what its service no longer has. Trying again can't mend it, so it wraps
// executor.ErrFinal, as every target's answer does that trying again can't mend.
var errGone = fmt.Errorf("%w: the service no longer has it", executor.ErrFinal)

// acknowledgedTrail is the states a case acknowledged, and moved no further, has passed through.
var acknowledgedTrail = []cases.State{cases.Received, cases.Acknowledged}

// expectSteps checks that run's steps started and ended at want.
func expectSteps(t *testing.T, run executor.RunTimes, want []executor.StepTimes) {
	t.Helper()
	if !sameTimes(run.Steps, want) {
		t.Errorf("run %d's steps started and ended at %s, want %s", run.Number, described(run.Steps), described(want))
	}
}

func TestAnApprovalOfAnEventNoLongerHeldFailsAndTheCaseTakesAnotherPlan(t *testing.T) {
	clock := newWatchedClock()
	store := caseStore(t, clock.ManualClock)
	approval := report("held-1")
	number := acknowledged(t, store, approval)
	var calls trail
	// eventX lapsed at its expiry while it was held: the hold store holds it no longer, and the relay never had it.
	holds := newHoldStore(&calls, nil)
	relay := newMemoryRelay(&calls, nil)
	plan, err := plans.Approval{Case: approval, Events: []string{eventX}, Author: authorA}.Plan(policy)
	if err != nil {
		t.Fatalf("Plan: %v", err)
	}
	dir := t.TempDir()
	var log lines
	targets := executor.Targets{Relay: relay, Reader: relay, Holds: holds,
		Bans: banfile.NewWriter(filepath.Join(t.TempDir(), "bans"), nil), Cases: store, Runners: runners(&runner{})}
	e := open(t, dir, clock.ManualClock, executor.Options{After: clock.After, Log: log.log, Targets: targets})
	ctx, stop := context.WithCancel(context.Background())
	defer stop()
	ran := make(chan error, 1)
	go func() { ran <- e.Run(ctx, plan) }()
	if err := clock.expectEnd(t, ran, stop); !errors.Is(err, executor.ErrFinal) || !errors.Is(err, errNotHeld) {
		t.Fatalf("Run: %v, want the hold store's answer, which trying again can't mend", err)
	}
	if got, want := calls.list(), []string{"approve " + eventX}; !slices.Equal(got, want) {
		t.Errorf("the hold store and the relay took %q, want %q", got, want)
	}
	if got := states(t, store, number); !slices.Equal(got, acknowledgedTrail) {
		t.Errorf("the case passed through %v, want %v: the run ended before its move", got, acknowledgedTrail)
	}
	logged := log.all()
	if len(logged) != 1 || !strings.Contains(logged[0], "step 2 of 6 (import)") {
		t.Errorf("logged %q, want one line, naming the step that failed by its place and kind", logged)
	}
	for _, line := range logged {
		for _, private := range []string{eventX, authorA, reason, plan.Ticket} {
			if strings.Contains(line, private) {
				t.Errorf("the log line %q gives what the plan names", line)
			}
		}
	}

	release := plans.Plan{Ticket: plan.Ticket, Why: reason, Steps: []plans.Step{
		{Kind: plans.KindRelease, Events: []string{eventX}},
		{Kind: plans.KindMove, To: cases.Decided},
	}}
	if err := e.Run(context.Background(), release); err != nil {
		t.Fatalf("a plan for the case once its approval failed: %v", err)
	}
	if got, want := calls.list(), []string{"approve " + eventX, "release " + eventX}; !slices.Equal(got, want) {
		t.Errorf("the hold store and the relay took %q, want %q", got, want)
	}
	if got := states(t, store, number); !slices.Equal(got, decidedTrail) {
		t.Errorf("the case passed through %v, want %v", got, decidedTrail)
	}
	e.Close()

	times := timesOf(t, dir, clock.ManualClock, targets, "held-1")
	if len(times) != 2 {
		t.Fatalf("the journal holds %d runs of the case, want the approval's and the release's", len(times))
	}
	expectSteps(t, times[0], []executor.StepTimes{stepAt(0, 0), failedAt(0, 0), stepAt(none, none),
		stepAt(none, none), stepAt(none, none), stepAt(none, none)})
	expectSteps(t, times[1], []executor.StepTimes{stepAt(0, 0), stepAt(0, 0)})
}

// TestAMoveTheCaseCantMakeEndsItsRunFailed: a case a member of staff decided and closed while its plan ran can't make
// the plan's move, which trying again can't mend, so the run ends there, failed.
func TestAMoveTheCaseCantMakeEndsItsRunFailed(t *testing.T) {
	clock := newWatchedClock()
	store := caseStore(t, clock.ManualClock)
	number := acknowledged(t, store, report("report-1"))
	dir := t.TempDir()
	steps := &runner{Answer: func(step plans.Step, before int) error {
		if step.Kind != plans.KindNotifyReporter || before > 0 { // the plan's last step before its move, once
			return nil
		}
		for _, to := range []cases.State{cases.Decided, cases.Closed} {
			if _, err := store.Apply(number, casejournal.Move(to), "staff:moderator-1"); err != nil {
				t.Errorf("Apply: %v", err)
			}
		}
		return nil
	}}
	targets := executor.Targets{Cases: store, Runners: runners(steps)}
	e := open(t, dir, clock.ManualClock, executor.Options{After: clock.After, Targets: targets})
	ctx, stop := context.WithCancel(context.Background())
	defer stop()
	ran := make(chan error, 1)
	go func() { ran <- e.Run(ctx, decision("report-1")) }()
	if err := clock.expectEnd(t, ran, stop); !errors.Is(err, executor.ErrFinal) || !errors.Is(err, cases.NotAMove) {
		t.Fatalf("Run: %v, want cases.NotAMove, which trying again can't mend", err)
	}
	expectEndedAtItsMove(t, e, steps, dir, clock.ManualClock, targets)
}

// TestAMoveOfACaseTheJournalNoLongerHasEndsItsRunFailed: a run that goes on after a stop with a case journal that
// doesn't have its case, as one put back from an older copy, has nothing to move, which trying again can't mend, so it
// ends there, failed.
func TestAMoveOfACaseTheJournalNoLongerHasEndsItsRunFailed(t *testing.T) {
	clock := newWatchedClock()
	store := caseStore(t, clock.ManualClock)
	acknowledged(t, store, report("report-1"))
	dir := t.TempDir()
	stopped, crash := context.WithCancel(context.Background())
	defer crash()
	// The journal's writes: its header, then the plan, after which the process stops.
	files := &crashingFiles{Files: journal.SystemFiles(), at: 2, crash: crash}
	first := open(t, dir, clock.ManualClock, executor.Options{Files: files,
		Targets: executor.Targets{Cases: store, Runners: runners(&runner{})}})
	if err := first.Run(stopped, decision("report-1")); !errors.Is(err, context.Canceled) {
		t.Fatalf("Run stopped by the crash: %v", err)
	}
	first.Close()

	steps := &runner{}
	targets := executor.Targets{Cases: caseStore(t, clock.ManualClock), Runners: runners(steps)}
	e := open(t, dir, clock.ManualClock, executor.Options{After: clock.After, Targets: targets})
	ctx, stop := context.WithCancel(context.Background())
	defer stop()
	resumed := make(chan error, 1)
	go func() { resumed <- e.Resume(ctx) }()
	if err := clock.expectEnd(t, resumed, stop); !errors.Is(err, executor.ErrFinal) ||
		!errors.Is(err, casejournal.ErrNoCase) {
		t.Fatalf("Resume: %v, want casejournal.ErrNoCase, which trying again can't mend", err)
	}
	expectEndedAtItsMove(t, e, steps, dir, clock.ManualClock, targets)
}

// expectEndedAtItsMove checks that e's run of decision for report-1 ran each step before its move once, on steps, and
// ended failed at the move, by the journal e keeps in dir, and that the case then takes another plan. It closes e.
func expectEndedAtItsMove(t *testing.T, e *executor.Executor, steps *runner, dir string, clock *testkit.ManualClock,
	targets executor.Targets) {
	t.Helper()
	if got := steps.kinds(); !equalKinds(got, decisionKinds) {
		t.Errorf("the runners ran %v, want each step before the move once, %v", got, decisionKinds)
	}
	if err := e.Run(context.Background(), labelPlan("report-1")); err != nil {
		t.Errorf("a plan for the case once its last run failed: %v", err)
	}
	e.Close()

	times := timesOf(t, dir, clock, targets, "report-1")
	if len(times) != 2 {
		t.Fatalf("the journal holds %d runs of the case, want 2", len(times))
	}
	expectSteps(t, times[0], []executor.StepTimes{stepAt(0, 0), stepAt(0, 0), stepAt(0, 0), stepAt(0, 0),
		failedAt(0, 0)})
}

func TestResumeReturnsOnceEachRunHasFinishedOrFailed(t *testing.T) {
	clock := newWatchedClock()
	store := caseStore(t, clock.ManualClock)
	first := acknowledged(t, store, report("report-1"))
	second := acknowledged(t, store, report("report-2"))
	// Each case's seal fails until the resume; then it can't succeed for the first case, and succeeds for the second.
	var resuming atomic.Bool
	steps := &runner{Answer: func(step plans.Step, _ int) error {
		switch {
		case step.Kind != plans.KindSeal:
			return nil
		case !resuming.Load():
			return errUnavailable
		case step.Ticket == ticketOf("report-1"):
			return errGone
		}
		return nil
	}}
	e := open(t, t.TempDir(), clock.ManualClock, executor.Options{After: clock.After,
		Targets: executor.Targets{Cases: store, Runners: runners(steps)}})
	for _, id := range []string{"report-1", "report-2"} {
		ctx, cancel := context.WithCancel(context.Background())
		ran := make(chan error, 1)
		go func() { ran <- e.Run(ctx, decision(id)) }()
		select {
		case <-clock.waits:
		case err := <-ran:
			t.Fatalf("Run returned (%v) before it waited to try its seal again", err)
		}
		cancel()
		if err := <-ran; !errors.Is(err, context.Canceled) {
			t.Fatalf("Run, its context ended while it waited: %v", err)
		}
	}

	resuming.Store(true)
	ctx, stop := context.WithCancel(context.Background())
	defer stop()
	resumed := make(chan error, 1)
	go func() { resumed <- e.Resume(ctx) }()
	if err := clock.expectEnd(t, resumed, stop); !errors.Is(err, errGone) {
		t.Fatalf("Resume: %v, want the first case's seal's answer", err)
	}
	if got := states(t, store, first); !slices.Equal(got, acknowledgedTrail) {
		t.Errorf("the first case passed through %v, want %v", got, acknowledgedTrail)
	}
	if got := states(t, store, second); !slices.Equal(got, decidedTrail) {
		t.Errorf("the second case passed through %v, want %v", got, decidedTrail)
	}
	for _, id := range []string{"report-1", "report-2"} {
		if err := e.Run(context.Background(), labelPlan(id)); err != nil {
			t.Errorf("a plan for %s once its last run ended: %v", id, err)
		}
	}
}

func TestAnImportTheRelayNeverKeepsFailsAfterItsTries(t *testing.T) {
	tests := []struct {
		name  string
		tries int
		waits []time.Duration // the waits between the tries, by the default backoff
	}{
		{"the default, five tries", 0, []time.Duration{time.Second, 2 * time.Second, 4 * time.Second, 8 * time.Second}},
		{"one try", 1, nil},
		{"three tries", 3, []time.Duration{time.Second, 2 * time.Second}},
	}
	for _, c := range tests {
		t.Run(c.name, func(t *testing.T) {
			clock := newWatchedClock()
			var calls trail
			holds := newHoldStore(&calls, map[string][]byte{eventX: heldX})
			// The relay drops every import, as one that holds the event's deletion does.
			relay := newMemoryRelay(&calls, nil)
			relay.drops = 100
			plan := plans.Plan{Ticket: ticketOf("held-1"), Why: reason, Steps: []plans.Step{
				{Kind: plans.KindImport, Events: []string{eventX}},
				{Kind: plans.KindRelease, Events: []string{eventX}},
			}}
			e := open(t, t.TempDir(), clock.ManualClock, executor.Options{After: clock.After, ImportTries: c.tries,
				Targets: executor.Targets{Relay: relay, Reader: relay, Holds: holds}})
			ctx, stop := context.WithCancel(context.Background())
			defer stop()
			ran := make(chan error, 1)
			go func() { ran <- e.Run(ctx, plan) }()
			for _, wait := range c.waits {
				clock.expectWait(t, ran, wait)
			}
			err := clock.expectEnd(t, ran, stop)
			if !errors.Is(err, executor.ErrFinal) || !errors.Is(err, executor.ErrNotImported) {
				t.Fatalf("Run: %v, want ErrNotImported, which trying again can't mend once the tries are spent", err)
			}
			want := slices.Repeat([]string{"approve " + eventX, "import " + eventX}, len(c.waits)+1)
			if got := calls.list(); !slices.Equal(got, want) {
				t.Errorf("the hold store and the relay took\n%q, want\n%q: nothing released", got, want)
			}
			if _, held := holds.holding()[eventX]; !held {
				t.Error("the hold store let the event go, which the relay never kept")
			}
		})
	}
}

func TestOpenRefusesImportTriesBelowZero(t *testing.T) {
	_, err := executor.Open(executor.Options{Dir: t.TempDir(), Name: "runs", ImportTries: -1})
	if !errors.Is(err, executor.ErrOptions) {
		t.Errorf("Open: %v, want ErrOptions", err)
	}
}

func TestAnEvictionOfOneValueTooLongForAControlLineEndsItsRunFailed(t *testing.T) {
	clock := newWatchedClock()
	address := "30402:" + authorA + ":" + strings.Repeat("x", control.MaxLineBytes)
	plan := plans.Plan{Ticket: ticketOf("report-1"), Why: reason, Steps: []plans.Step{
		{Kind: plans.KindEvict, Addresses: []string{address}},
	}}
	s := newServices(t)
	e := open(t, t.TempDir(), clock.ManualClock, executor.Options{After: clock.After,
		Targets: s.targets(t, nil, nil, &runner{})})
	ctx, stop := context.WithCancel(context.Background())
	defer stop()
	ran := make(chan error, 1)
	go func() { ran <- e.Run(ctx, plan) }()
	if err := clock.expectEnd(t, ran, stop); !errors.Is(err, executor.ErrFinal) || !errors.Is(err, control.TooLong) {
		t.Fatalf("Run: %v, want control.TooLong, which trying again can't mend for one value", err)
	}
	if got := s.search.Evicted(); len(got) > 0 {
		t.Errorf("search evicted %d times, want none", len(got))
	}
}
