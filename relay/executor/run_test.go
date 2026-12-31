package executor_test

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/executor"
	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// decision is a plan for the case whose ID is id: four steps the runners take, then the move that decides the case.
func decision(id string) plans.Plan {
	return plans.Plan{Ticket: ticketOf(id), Why: reason, Steps: []plans.Step{
		{Kind: plans.KindSeal, Ticket: ticketOf(id), Events: []string{eventX}},
		{Kind: plans.KindLabel, Label: plans.LabelRemoved, Namespace: namespace, Events: []string{eventX}},
		{Kind: plans.KindNotifyAuthor, Outcome: plans.OutcomeRemoved, Keys: []string{authorA}},
		{Kind: plans.KindNotifyReporter, Outcome: plans.OutcomeRemoved},
		{Kind: plans.KindMove, To: cases.Decided},
	}}
}

// decisionKinds are the kinds of decision's steps the runners take, in order.
var decisionKinds = []plans.Kind{plans.KindSeal, plans.KindLabel, plans.KindNotifyAuthor, plans.KindNotifyReporter}

// decidedTrail is the states a case passes through once a decision's plan has run.
var decidedTrail = []cases.State{cases.Received, cases.Acknowledged, cases.Decided}

func TestARunDoesEachStepOnceInOrder(t *testing.T) {
	clock := testkit.NewManualClock(start)
	store := caseStore(t, clock)
	number := acknowledged(t, store, report("report-1"))
	steps := &runner{}
	e := open(t, t.TempDir(), clock, executor.Options{Targets: executor.Targets{Cases: store, Runners: runners(steps)}})

	if err := e.Run(context.Background(), decision("report-1")); err != nil {
		t.Fatalf("Run: %v", err)
	}
	if got := steps.kinds(); !equalKinds(got, decisionKinds) {
		t.Errorf("the runners ran %v, want %v", got, decisionKinds)
	}
	if got := states(t, store, number); !slices.Equal(got, decidedTrail) {
		t.Errorf("the case passed through %v, want %v", got, decidedTrail)
	}
}

func TestARunResumesAfterACrashAfterEachRecord(t *testing.T) {
	steps := len(decision("report-1").Steps)
	// recorded is how many of the steps' records the journal held when the process stopped, each step's start, then
	// its end: none, after the plan alone, to all.
	for recorded := 0; recorded <= 2*steps; recorded++ {
		t.Run(fmt.Sprintf("%d records", recorded), func(t *testing.T) {
			clock := testkit.NewManualClock(start)
			store := caseStore(t, clock)
			number := acknowledged(t, store, report("report-1"))
			dir := t.TempDir()
			ctx, crash := context.WithCancel(context.Background())
			defer crash()
			// The journal's writes: its header, the plan, then each step's start and end.
			files := &crashingFiles{Files: journal.SystemFiles(), at: 2 + recorded, crash: crash}
			before := &runner{}
			first := open(t, dir, clock, executor.Options{Files: files,
				Targets: executor.Targets{Cases: store, Runners: runners(before)}})
			err := first.Run(ctx, decision("report-1"))
			if recorded < 2*steps && !errors.Is(err, context.Canceled) || recorded == 2*steps && err != nil {
				t.Fatalf("Run stopped by the crash: %v", err)
			}
			first.Close()

			after := &runner{}
			second := open(t, dir, clock, executor.Options{Targets: executor.Targets{Cases: store,
				Runners: runners(after)}})
			if err := second.Resume(context.Background()); err != nil {
				t.Fatalf("Resume: %v", err)
			}
			// The steps done ran before the crash; one whose start was the last record didn't, the crash coming
			// before its first try.
			ranBefore := min(recorded/2, len(decisionKinds))
			if got, want := before.kinds(), decisionKinds[:ranBefore]; !equalKinds(got, want) {
				t.Errorf("before the crash the runners ran %v, want %v", got, want)
			}
			if got, want := after.kinds(), decisionKinds[ranBefore:]; !equalKinds(got, want) {
				t.Errorf("the resume ran %v, want %v", got, want)
			}
			if got := states(t, store, number); !slices.Equal(got, decidedTrail) {
				t.Errorf("the case passed through %v, want %v", got, decidedTrail)
			}
			again := &runner{}
			third := open(t, dir, clock, executor.Options{Targets: executor.Targets{Cases: store,
				Runners: runners(again)}})
			if err := third.Resume(context.Background()); err != nil || len(again.kinds()) > 0 {
				t.Errorf("a resume after the run finished ran %v (%v), want nothing", again.kinds(), err)
			}
		})
	}
}

func TestAStepWhoseRecordWasLostRunsOnResume(t *testing.T) {
	// lost is the place, from 0, of the step record whose write the disk refused: each step's start, then its end.
	for lost := range 2 * len(decision("report-1").Steps) {
		t.Run(fmt.Sprintf("record %d", lost), func(t *testing.T) {
			clock := testkit.NewManualClock(start)
			store := caseStore(t, clock)
			number := acknowledged(t, store, report("report-1"))
			dir := t.TempDir()
			ctx, crash := context.WithCancel(context.Background())
			defer crash()
			// The journal's writes: its header, the plan, then each step's start and end.
			files := &crashingFiles{Files: journal.SystemFiles(), at: 3 + lost, fail: true, crash: crash}
			before := &runner{}
			first := open(t, dir, clock, executor.Options{Files: files,
				Targets: executor.Targets{Cases: store, Runners: runners(before)}})
			if err := first.Run(ctx, decision("report-1")); !errors.Is(err, errCrashed) {
				t.Fatalf("Run, its record lost: %v, want the write's error", err)
			}
			first.Close()

			after := &runner{}
			second := open(t, dir, clock, executor.Options{Targets: executor.Targets{Cases: store,
				Runners: runners(after)}})
			if err := second.Resume(context.Background()); err != nil {
				t.Fatalf("Resume: %v", err)
			}
			// A step whose start was lost never ran, so it runs once; one whose end was lost ran, so it runs again;
			// every other step runs once.
			ranBefore := min((lost+1)/2, len(decisionKinds))
			if got, want := before.kinds(), decisionKinds[:ranBefore]; !equalKinds(got, want) {
				t.Errorf("before the crash the runners ran %v, want %v", got, want)
			}
			if got, want := after.kinds(), decisionKinds[min(lost/2, len(decisionKinds)):]; !equalKinds(got, want) {
				t.Errorf("the resume ran %v, want %v", got, want)
			}
			if got := states(t, store, number); !slices.Equal(got, decidedTrail) {
				t.Errorf("the case passed through %v, want %v: a move run again moves it no further", got,
					decidedTrail)
			}
		})
	}
}

func TestARunWaitsForItsCasesLastPlanToFinish(t *testing.T) {
	clock := testkit.NewManualClock(start)
	store := caseStore(t, clock)
	number := acknowledged(t, store, report("report-1"))
	dir := t.TempDir()
	ctx, crash := context.WithCancel(context.Background())
	defer crash()
	files := &crashingFiles{Files: journal.SystemFiles(), at: 3, crash: crash}
	first := open(t, dir, clock, executor.Options{Files: files,
		Targets: executor.Targets{Cases: store, Runners: runners(&runner{})}})
	if err := first.Run(ctx, decision("report-1")); !errors.Is(err, context.Canceled) {
		t.Fatalf("Run stopped by the crash: %v", err)
	}
	first.Close()

	steps := &runner{}
	second := open(t, dir, clock, executor.Options{Targets: executor.Targets{Cases: store,
		Runners: runners(steps)}})
	if err := second.Run(context.Background(), decision("report-1")); !errors.Is(err, executor.ErrBusy) {
		t.Fatalf("a second plan for a case whose plan hasn't finished: %v, want ErrBusy", err)
	}
	if len(steps.kinds()) > 0 {
		t.Errorf("a refused plan ran %v", steps.kinds())
	}
	if err := second.Resume(context.Background()); err != nil {
		t.Fatalf("Resume: %v", err)
	}
	appealed(t, store, number)
	if err := second.Run(context.Background(), decision("report-1")); err != nil {
		t.Errorf("a plan for the case once its last plan finished: %v", err)
	}
}

// TestARunRefusesAPlanWhoseMoveItsCaseCantMake: a plan that moves its case runs only while the case can make that move,
// so one made before someone else decided the case does nothing at all: it's refused, no step of it runs, and nothing
// is journaled. A plan that moves nothing runs wherever its case stands.
func TestARunRefusesAPlanWhoseMoveItsCaseCantMake(t *testing.T) {
	tests := []struct {
		name  string
		moves []cases.State // where the case of report-1 moved once it opened; nil for no case at all
		want  error
	}{
		{"a case decided already", []cases.State{cases.Acknowledged, cases.Decided}, cases.NotAMove},
		{"a case closed", []cases.State{cases.Acknowledged, cases.Decided, cases.Closed}, cases.NotAMove},
		{"a case not acknowledged yet", []cases.State{}, cases.NotAMove},
		{"a case the case journal doesn't have", nil, casejournal.ErrNoCase},
	}
	for _, c := range tests {
		t.Run(c.name, func(t *testing.T) {
			clock := testkit.NewManualClock(start)
			store := caseStore(t, clock)
			number := cases.TicketNumberOf("report-1")
			if c.moves != nil {
				if _, err := store.OpenCase(report("report-1"), "system:intake"); err != nil {
					t.Fatal(err)
				}
			}
			for _, to := range c.moves {
				if _, err := store.Apply(number, casejournal.Move(to), "staff:moderator-1"); err != nil {
					t.Fatalf("a move to %s: %v", to, err)
				}
			}
			steps := &runner{}
			e := open(t, t.TempDir(), clock, executor.Options{Targets: executor.Targets{Cases: store,
				Runners: runners(steps)}})
			err := e.Run(context.Background(), decision("report-1"))
			if !errors.Is(err, c.want) || errors.Is(err, executor.ErrFinal) {
				t.Fatalf("Run: %v, want it refused with %v before anything runs", err, c.want)
			}
			if isStale := errors.Is(err, executor.ErrStale); isStale != (c.want == cases.NotAMove) {
				t.Errorf("Run: %v, wrapping ErrStale %t; want so for a case that can't make the move", err, isStale)
			}
			if times, err := e.Times(number); err != nil || len(times) > 0 || len(steps.kinds()) > 0 {
				t.Errorf("the refused plan journaled %d runs (%v) and ran %v, want none", len(times), err, steps.kinds())
			}
			if err := e.Run(context.Background(), labelPlan("report-1")); err != nil {
				t.Errorf("a plan that moves nothing: %v", err)
			}
		})
	}
}

func TestARunRefusesAPlanItCantRunAndJournalsNothing(t *testing.T) {
	broken := decision("report-1")
	broken.Why = "Not A Reason"
	cases := []struct {
		name    string
		plan    plans.Plan
		targets func(steps *runner) executor.Targets
		want    func(err error) bool
	}{
		{"a step whose kind has no target", decision("report-1"), func(steps *runner) executor.Targets {
			given := runners(steps)
			delete(given, plans.KindLabel)
			return executor.Targets{Runners: given}
		}, func(err error) bool { return errors.Is(err, executor.ErrNoTarget) }},
		{"a move with no case journal", decision("report-1"), func(steps *runner) executor.Targets {
			return executor.Targets{Runners: runners(steps)}
		}, func(err error) bool { return errors.Is(err, executor.ErrNoTarget) }},
		{"a plan ParsePlan refuses", broken, func(steps *runner) executor.Targets {
			return executor.Targets{Runners: runners(steps)}
		}, func(err error) bool { var refusals strict.Errors; return errors.As(err, &refusals) }},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			clock := testkit.NewManualClock(start)
			dir := t.TempDir()
			steps := &runner{}
			e := open(t, dir, clock, executor.Options{Targets: c.targets(steps)})
			if err := e.Run(context.Background(), c.plan); !c.want(err) {
				t.Fatalf("Run: %v", err)
			}
			if len(steps.kinds()) > 0 {
				t.Errorf("a refused plan ran %v", steps.kinds())
			}
			e.Close()
			again := open(t, dir, clock, executor.Options{Targets: executor.Targets{Runners: runners(steps)}})
			if err := again.Resume(context.Background()); err != nil || len(steps.kinds()) > 0 {
				t.Errorf("the refused plan was journaled: a resume ran %v (%v)", steps.kinds(), err)
			}
		})
	}
}

func TestOpenRefusesAnUnfinishedRunWhoseStepsHaveNoTarget(t *testing.T) {
	clock := testkit.NewManualClock(start)
	store := caseStore(t, clock)
	acknowledged(t, store, report("report-1"))
	dir := t.TempDir()
	ctx, crash := context.WithCancel(context.Background())
	defer crash()
	files := &crashingFiles{Files: journal.SystemFiles(), at: 3, crash: crash}
	first := open(t, dir, clock, executor.Options{Files: files,
		Targets: executor.Targets{Cases: store, Runners: runners(&runner{})}})
	if err := first.Run(ctx, decision("report-1")); !errors.Is(err, context.Canceled) {
		t.Fatalf("Run stopped by the crash: %v", err)
	}
	first.Close()

	given := runners(&runner{})
	delete(given, plans.KindNotifyReporter)
	_, err := executor.Open(executor.Options{Dir: dir, Name: "runs", Now: clock.Now, After: clock.After,
		Targets: executor.Targets{Cases: store, Runners: given}})
	if !errors.Is(err, executor.ErrNoTarget) {
		t.Errorf("Open with no target for an unfinished run's step: %v, want ErrNoTarget", err)
	}
}
