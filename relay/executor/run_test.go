package executor_test

import (
	"context"
	"errors"
	"slices"
	"testing"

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

func TestARunResumesAfterACrashAfterEachStep(t *testing.T) {
	steps := len(decision("report-1").Steps)
	// recorded is how many steps the journal held when the process stopped: none, after the plan alone, to all.
	for recorded := 0; recorded <= steps; recorded++ {
		t.Run(stepsName(recorded), func(t *testing.T) {
			clock := testkit.NewManualClock(start)
			store := caseStore(t, clock)
			number := acknowledged(t, store, report("report-1"))
			dir := t.TempDir()
			ctx, crash := context.WithCancel(context.Background())
			defer crash()
			// The journal's writes: its header, the plan, then each step's record.
			files := &crashingFiles{Files: journal.SystemFiles(), at: 2 + recorded, crash: crash}
			before := &runner{}
			first := open(t, dir, clock, executor.Options{Files: files,
				Targets: executor.Targets{Cases: store, Runners: runners(before)}})
			err := first.Run(ctx, decision("report-1"))
			if recorded < steps && !errors.Is(err, context.Canceled) || recorded == steps && err != nil {
				t.Fatalf("Run stopped by the crash: %v", err)
			}
			first.Close()

			after := &runner{}
			second := open(t, dir, clock, executor.Options{Targets: executor.Targets{Cases: store,
				Runners: runners(after)}})
			if err := second.Resume(context.Background()); err != nil {
				t.Fatalf("Resume: %v", err)
			}
			ranBefore := min(recorded, len(decisionKinds))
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

func TestAStepWhoseRecordWasLostRunsAgainOnResume(t *testing.T) {
	for lost := range len(decision("report-1").Steps) {
		t.Run(stepsName(lost), func(t *testing.T) {
			clock := testkit.NewManualClock(start)
			store := caseStore(t, clock)
			number := acknowledged(t, store, report("report-1"))
			dir := t.TempDir()
			ctx, crash := context.WithCancel(context.Background())
			defer crash()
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
			// The step whose record was lost ran, so it runs again; every other step runs once.
			ranBefore := min(lost+1, len(decisionKinds))
			if got, want := before.kinds(), decisionKinds[:ranBefore]; !equalKinds(got, want) {
				t.Errorf("before the crash the runners ran %v, want %v", got, want)
			}
			if got, want := after.kinds(), decisionKinds[min(lost, len(decisionKinds)):]; !equalKinds(got, want) {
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
	if err := second.Run(context.Background(), decision("report-1")); err != nil {
		t.Errorf("a plan for the case once its last plan finished: %v", err)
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

// stepsName names a subtest by a count of steps.
func stepsName(count int) string {
	return "step " + string(rune('0'+count))
}
