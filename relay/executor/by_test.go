package executor_test

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/executor"
	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// member is the member of staff the tests' orders are by.
const member casejournal.Actor = "staff:7f3a"

// caseStoreIn opens a case journal named "cases" in dir, on clock, and closes it when the test ends.
func caseStoreIn(t *testing.T, dir string, clock *testkit.ManualClock) *casejournal.Store {
	t.Helper()
	store, err := casejournal.Open(casejournal.Options{Dir: dir, Name: "cases", Now: clock.Now,
		AuditKey: auditKey(t, "audit"), Random: testkit.Random("cases")})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = store.Close() })
	return store
}

// movedBy is who the case journal in dir records the move of the case numbered n to decided as made by, or "" when
// it records none.
func movedBy(t *testing.T, dir string, n cases.TicketNumber) casejournal.Actor {
	t.Helper()
	file, err := os.Open(filepath.Join(dir, "cases"))
	if err != nil {
		t.Fatal(err)
	}
	defer file.Close()
	lines := bufio.NewScanner(file)
	lines.Scan() // the header
	for lines.Scan() {
		var l struct {
			Actor casejournal.Actor `json:"actor"`
			Op    string            `json:"op"`
			Case  string            `json:"case"`
			Data  struct {
				To cases.State `json:"to"`
			} `json:"data"`
		}
		if json.Unmarshal(lines.Bytes(), &l) == nil && l.Op == "move" && l.Case == n.String() &&
			l.Data.To == cases.Decided {
			return l.Actor
		}
	}
	return ""
}

// TestARunAMemberOrderedMovesTheCaseAsTheirs: a run RunBy gives a member of staff moves its case, the decision, as
// the member's in the case journal; one Run gives moves it as the executor's own.
func TestARunAMemberOrderedMovesTheCaseAsTheirs(t *testing.T) {
	tests := []struct {
		name string
		run  func(e *executor.Executor, plan plans.Plan) error
		by   casejournal.Actor
	}{
		{"by a member", func(e *executor.Executor, plan plans.Plan) error {
			return e.RunBy(context.Background(), plan, member)
		}, member},
		{"by the executor", func(e *executor.Executor, plan plans.Plan) error {
			return e.Run(context.Background(), plan)
		}, executor.Actor},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			clock := testkit.NewManualClock(start)
			dir := t.TempDir()
			store := caseStoreIn(t, dir, clock)
			number := acknowledged(t, store, report("report-1"))
			e := open(t, t.TempDir(), clock, executor.Options{Targets: executor.Targets{Cases: store,
				Runners: runners(&runner{})}})
			if err := tc.run(e, decision("report-1")); err != nil {
				t.Fatalf("the run: %v", err)
			}
			if got := movedBy(t, dir, number); got != tc.by {
				t.Errorf("the case was decided by %q, want %q", got, tc.by)
			}
		})
	}
}

// TestARunAMemberOrderedGoesOnAsTheirsAfterAStop: the journal keeps who ordered a run, so a Resume after a stop
// moves its case as theirs.
func TestARunAMemberOrderedGoesOnAsTheirsAfterAStop(t *testing.T) {
	clock := testkit.NewManualClock(start)
	casesDir, dir := t.TempDir(), t.TempDir()
	store := caseStoreIn(t, casesDir, clock)
	number := acknowledged(t, store, report("report-1"))
	ctx, crash := context.WithCancel(context.Background())
	defer crash()
	// The journal's writes: its header, the plan, then the first step's start, after which the process stops.
	files := &crashingFiles{Files: journal.SystemFiles(), at: 3, crash: crash}
	first := open(t, dir, clock, executor.Options{Files: files,
		Targets: executor.Targets{Cases: store, Runners: runners(&runner{})}})
	if err := first.RunBy(ctx, decision("report-1"), member); !errors.Is(err, context.Canceled) {
		t.Fatalf("RunBy stopped by the crash: %v", err)
	}
	first.Close()

	second := open(t, dir, clock, executor.Options{Targets: executor.Targets{Cases: store,
		Runners: runners(&runner{})}})
	if err := second.Resume(context.Background()); err != nil {
		t.Fatalf("Resume: %v", err)
	}
	if got := movedBy(t, casesDir, number); got != member {
		t.Errorf("the case was decided by %q after the stop, want the member who ordered it, %q", got, member)
	}
}

// TestRunByRefusesARunByOneWhoIsntAMemberOfStaff: RunBy refuses, journaling and running nothing, a run for anyone
// but a member of staff, as casejournal.Actor.IsStaff names one.
func TestRunByRefusesARunByOneWhoIsntAMemberOfStaff(t *testing.T) {
	for _, by := range []casejournal.Actor{"", "system:executor", "system:rights", "staff:", "staff:7f 3a",
		"7f3a"} {
		t.Run(string(by), func(t *testing.T) {
			clock := testkit.NewManualClock(start)
			store := caseStore(t, clock)
			number := acknowledged(t, store, report("report-1"))
			steps := &runner{}
			e := open(t, t.TempDir(), clock, executor.Options{Targets: executor.Targets{Cases: store,
				Runners: runners(steps)}})
			if err := e.RunBy(context.Background(), decision("report-1"), by); !errors.Is(err,
				executor.ErrNotStaff) {
				t.Fatalf("RunBy by %q = %v, want ErrNotStaff", by, err)
			}
			times, err := e.Times(number)
			if err != nil || len(times) > 0 || len(steps.kinds()) > 0 {
				t.Errorf("the refused run journaled %d runs (%v) and ran %v, want none", len(times), err,
					steps.kinds())
			}
			if got := states(t, store, number); !slices.Equal(got, decidedTrail[:2]) {
				t.Errorf("the case passed through %v, want it left acknowledged", got)
			}
		})
	}
}

// TestARunnerIsGivenWhenItsStepFirstStarted: a Runner is given the time its step first started, as the journal keeps
// it, on every try, those after a failure and after a stop too, so what it dates by it is the same each time.
func TestARunnerIsGivenWhenItsStepFirstStarted(t *testing.T) {
	clock := testkit.NewManualClock(start)
	store := caseStore(t, clock)
	acknowledged(t, store, report("report-1"))
	dir := t.TempDir()
	ctx, crash := context.WithCancel(context.Background())
	defer crash()
	// The label step, decision's second, fails twice, a minute passing each time, then the process stops.
	before := &runner{Answer: func(step plans.Step, tries int) error {
		if step.Kind != plans.KindLabel {
			return nil
		}
		clock.Advance(time.Minute)
		if tries == 1 {
			crash()
		}
		return errors.New("the relay refused the label")
	}}
	first := open(t, dir, clock, executor.Options{Backoff: executor.Backoff{Initial: time.Second, Max: time.Second,
		Multiplier: 1},
		After: instantly, Targets: executor.Targets{Cases: store, Runners: runners(before)}})
	if err := first.Run(ctx, decision("report-1")); !errors.Is(err, context.Canceled) {
		t.Fatalf("Run stopped by the crash: %v", err)
	}
	first.Close()
	clock.Advance(time.Hour)
	after := &runner{}
	second := open(t, dir, clock, executor.Options{Targets: executor.Targets{Cases: store, Runners: runners(after)}})
	if err := second.Resume(context.Background()); err != nil {
		t.Fatalf("Resume: %v", err)
	}
	labelled := start // the seal step took no time, so the label step started when the run did
	for name, r := range map[string]*runner{"before the stop": before, "after it": after} {
		for index, step := range r.steps() {
			if step.Kind == plans.KindLabel && !r.startedAt(index).Equal(labelled) {
				t.Errorf("%s, a try of the label step was given %v, want when it first started, %v", name,
					r.startedAt(index), labelled)
			}
		}
	}
	if got := before.kinds(); !slices.Equal(got, []plans.Kind{plans.KindSeal, plans.KindLabel, plans.KindLabel}) {
		t.Errorf("before the stop the runners ran %v, want the seal, then the label twice", got)
	}
}

// instantly is a clock's After that has waited already.
func instantly(time.Duration) <-chan time.Time {
	waited := make(chan time.Time, 1)
	waited <- start
	return waited
}
