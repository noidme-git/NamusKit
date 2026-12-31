package executor_test

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/executor"
	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// none is a time a step's start or end doesn't have yet, in stepAt.
const none = -1

// stepAt is a step's start and end, each that many seconds after the tests' clocks start, or none.
func stepAt(started, done int) executor.StepTimes {
	return executor.StepTimes{Started: startPlus(started), Done: startPlus(done)}
}

// failedAt is a step that started, and failed for good, each that many seconds after the tests' clocks start.
func failedAt(started, failed int) executor.StepTimes {
	return executor.StepTimes{Started: startPlus(started), Failed: startPlus(failed)}
}

// startPlus is the time seconds after the tests' clocks start, or the zero time for none.
func startPlus(seconds int) time.Time {
	if seconds == none {
		return time.Time{}
	}
	return start.Add(time.Duration(seconds) * time.Second)
}

// taking is a runner's answer that takes as long on clock as takes gives for each kind of step, then fails a label
// step's first failures tries.
func taking(clock *testkit.ManualClock, takes map[plans.Kind]time.Duration,
	failures int) func(step plans.Step, before int) error {
	return func(step plans.Step, before int) error {
		clock.Advance(takes[step.Kind])
		return failingLabels(failures)(step, before)
	}
}

// sameTimes reports whether two lists of a run's step times are the same, in order.
func sameTimes(a, b []executor.StepTimes) bool {
	return slices.EqualFunc(a, b, func(a, b executor.StepTimes) bool {
		return a.Started.Equal(b.Started) && a.Done.Equal(b.Done) && a.Failed.Equal(b.Failed)
	})
}

// described writes a run's step times as a test's failure gives them: each step's start and end, by the clock, and
// when it failed for good, if it did.
func described(times []executor.StepTimes) string {
	clock := func(t time.Time) string {
		if t.IsZero() {
			return "-"
		}
		return t.UTC().Format("15:04:05")
	}
	var steps []string
	for _, step := range times {
		text := clock(step.Started) + " to " + clock(step.Done)
		if !step.Failed.IsZero() {
			text += " failed " + clock(step.Failed)
		}
		steps = append(steps, text)
	}
	return "[" + strings.Join(steps, ", ") + "]"
}

// timesOf reads back the times of the runs of the case whose ID is id, through an executor opened again in dir, so
// what it gives is what the journal holds, not what the executor that ran them kept.
func timesOf(t *testing.T, dir string, clock *testkit.ManualClock, targets executor.Targets,
	id string) []executor.RunTimes {
	t.Helper()
	e := open(t, dir, clock, executor.Options{Targets: targets})
	times, err := e.Times(cases.TicketNumberOf(id))
	if err != nil {
		t.Fatalf("Times: %v", err)
	}
	return times
}

// expectRun checks that times holds one run, number 1, of plan, whose steps started and were done at want.
func expectRun(t *testing.T, times []executor.RunTimes, plan plans.Plan, want []executor.StepTimes) {
	t.Helper()
	if len(times) != 1 {
		t.Fatalf("the journal holds %d runs of the case, want 1", len(times))
	}
	if times[0].Number != 1 || !samePlan(t, times[0].Plan, plan) {
		t.Errorf("the run read back is number %d of another plan, want number 1 of the plan run", times[0].Number)
	}
	if got := times[0].Steps; !sameTimes(got, want) {
		t.Errorf("the steps started and were done at %s, want %s", described(got), described(want))
	}
}

// samePlan reports whether two plans are the same, as the journal writes them.
func samePlan(t *testing.T, a, b plans.Plan) bool {
	t.Helper()
	first, err := json.Marshal(a)
	if err != nil {
		t.Fatal(err)
	}
	second, err := json.Marshal(b)
	if err != nil {
		t.Fatal(err)
	}
	return string(first) == string(second)
}

func TestTheJournalKeepsWhenEachStepStartedAndWasDone(t *testing.T) {
	cases := []struct {
		name     string
		takes    map[plans.Kind]time.Duration
		failures int             // how many tries of the label step fail before one succeeds
		waits    []time.Duration // the waits after them, by the default backoff
		want     []executor.StepTimes
	}{
		{"steps that take time", map[plans.Kind]time.Duration{plans.KindSeal: 5 * time.Second,
			plans.KindLabel: 2 * time.Second, plans.KindNotifyReporter: time.Minute}, 0, nil,
			[]executor.StepTimes{stepAt(0, 5), stepAt(5, 7), stepAt(7, 7), stepAt(7, 67), stepAt(67, 67)}},
		{"a step that starts at its first try and is done at the try that succeeds", nil, 2,
			[]time.Duration{time.Second, 2 * time.Second},
			[]executor.StepTimes{stepAt(0, 0), stepAt(0, 3), stepAt(3, 3), stepAt(3, 3), stepAt(3, 3)}},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			clock := newWatchedClock()
			store := caseStore(t, clock.ManualClock)
			acknowledged(t, store, report("report-1"))
			dir := t.TempDir()
			steps := &runner{Answer: taking(clock.ManualClock, c.takes, c.failures)}
			targets := executor.Targets{Cases: store, Runners: runners(steps)}
			e := open(t, dir, clock.ManualClock, executor.Options{After: clock.After, Targets: targets})
			ran := make(chan error, 1)
			go func() { ran <- e.Run(context.Background(), decision("report-1")) }()
			for _, wait := range c.waits {
				clock.expectWait(t, ran, wait)
			}
			if err := <-ran; err != nil {
				t.Fatalf("Run: %v", err)
			}
			e.Close()

			expectRun(t, timesOf(t, dir, clock.ManualClock, targets, "report-1"), decision("report-1"), c.want)
		})
	}
}

func TestAStepAStopInterruptedKeepsItsFirstStart(t *testing.T) {
	// The journal's writes: its header, the plan, then each step's start and end, so the label's start is the
	// fifth and its end the sixth.
	cases := []struct {
		name  string
		files func(crash func()) *crashingFiles
		ran   []plans.Kind // what the runners ran before the stop
	}{
		{"stopped once it had started", func(crash func()) *crashingFiles {
			return &crashingFiles{Files: journal.SystemFiles(), at: 5, crash: crash}
		}, []plans.Kind{plans.KindSeal}},
		{"done, but its end's line lost", func(crash func()) *crashingFiles {
			return &crashingFiles{Files: journal.SystemFiles(), at: 6, fail: true, crash: crash}
		}, []plans.Kind{plans.KindSeal, plans.KindLabel}},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			clock := testkit.NewManualClock(start)
			store := caseStore(t, clock)
			acknowledged(t, store, report("report-1"))
			dir := t.TempDir()
			ctx, crash := context.WithCancel(context.Background())
			defer crash()
			before := &runner{Answer: taking(clock, map[plans.Kind]time.Duration{plans.KindSeal: 5 * time.Second}, 0)}
			first := open(t, dir, clock, executor.Options{Files: c.files(crash),
				Targets: executor.Targets{Cases: store, Runners: runners(before)}})
			if err := first.Run(ctx, decision("report-1")); err == nil {
				t.Fatal("Run went on past the stop")
			}
			first.Close()
			if got := before.kinds(); !equalKinds(got, c.ran) {
				t.Fatalf("before the stop the runners ran %v, want %v", got, c.ran)
			}

			clock.Advance(time.Hour)
			targets := executor.Targets{Cases: store, Runners: runners(&runner{})}
			second := open(t, dir, clock, executor.Options{Targets: targets})
			if err := second.Resume(context.Background()); err != nil {
				t.Fatalf("Resume: %v", err)
			}
			second.Close()

			expectRun(t, timesOf(t, dir, clock, targets, "report-1"), decision("report-1"),
				[]executor.StepTimes{stepAt(0, 5), stepAt(5, 3605), stepAt(3605, 3605), stepAt(3605, 3605),
					stepAt(3605, 3605)})
		})
	}
}

func TestTimesGivesTheCasesRunsTheFirstFirstFinishedOrNot(t *testing.T) {
	clock := newWatchedClock()
	store := caseStore(t, clock.ManualClock)
	first := acknowledged(t, store, report("report-1"))
	acknowledged(t, store, report("report-2"))
	dir := t.TempDir()
	steps := &runner{Answer: failingLabels(1)}
	targets := executor.Targets{Cases: store, Runners: runners(steps)}
	e := open(t, dir, clock.ManualClock, executor.Options{After: clock.After, Targets: targets})

	// Run 1, for the first case, at 09:00, its label tried twice; run 2, for the second case, at 10:00; and run 3, for
	// the first case again, appealed since, at 11:00, stopped while it waits to try its label again.
	ran := make(chan error, 1)
	go func() { ran <- e.Run(context.Background(), decision("report-1")) }()
	clock.expectWait(t, ran, time.Second)
	if err := <-ran; err != nil {
		t.Fatalf("Run 1: %v", err)
	}
	clock.Advance(time.Hour - time.Second)
	if err := e.Run(context.Background(), decision("report-2")); err != nil {
		t.Fatalf("Run 2: %v", err)
	}
	clock.Advance(time.Hour)
	appealed(t, store, first)
	steps.Answer = func(step plans.Step, _ int) error {
		if step.Kind == plans.KindLabel {
			return errUnavailable
		}
		return nil
	}
	ctx, cancel := context.WithCancel(context.Background())
	go func() { ran <- e.Run(ctx, decision("report-1")) }()
	select {
	case <-clock.waits:
	case err := <-ran:
		t.Fatalf("Run 3 returned (%v) before it waited to try again", err)
	}
	cancel()
	if err := <-ran; !errors.Is(err, context.Canceled) {
		t.Fatalf("Run 3, its context ended while it waited: %v", err)
	}
	e.Close()

	type run struct {
		number int
		steps  []executor.StepTimes
	}
	for id, want := range map[string][]run{
		"report-1": {
			{1, []executor.StepTimes{stepAt(0, 0), stepAt(0, 1), stepAt(1, 1), stepAt(1, 1), stepAt(1, 1)}},
			{3, []executor.StepTimes{stepAt(7200, 7200), stepAt(7200, none), stepAt(none, none), stepAt(none, none),
				stepAt(none, none)}},
		},
		"report-2": {
			{2, []executor.StepTimes{stepAt(3600, 3600), stepAt(3600, 3600), stepAt(3600, 3600), stepAt(3600, 3600),
				stepAt(3600, 3600)}},
		},
		"report-3": nil,
	} {
		t.Run(id, func(t *testing.T) {
			times := timesOf(t, dir, clock.ManualClock, targets, id)
			if len(times) != len(want) {
				t.Fatalf("the journal holds %d runs of the case, want %d", len(times), len(want))
			}
			for index, run := range want {
				got := times[index]
				if got.Number != run.number || !samePlan(t, got.Plan, decision(id)) {
					t.Errorf("the case's run %d read back is number %d of another plan, want number %d of the "+
						"case's plan", index+1, got.Number, run.number)
				}
				if !sameTimes(got.Steps, run.steps) {
					t.Errorf("run %d's steps started and were done at %s, want %s", got.Number,
						described(got.Steps), described(run.steps))
				}
			}
		})
	}
}

func TestARunStopsBeforeAStepWhenTheClockGivesATimeALineCantHold(t *testing.T) {
	for name, wrong := range map[string]time.Time{
		"before 1970":                   time.Unix(-1, 0).UTC(),
		"past 2^53 − 1 seconds from it": time.Unix(1<<53, 0).UTC(),
	} {
		t.Run(name, func(t *testing.T) {
			clock := testkit.NewManualClock(start)
			store := caseStore(t, clock)
			acknowledged(t, store, report("report-1"))
			dir := t.TempDir()
			before := &runner{}
			first, err := executor.Open(executor.Options{Dir: dir, Name: "runs", Now: func() time.Time { return wrong },
				After: clock.After, Random: testkit.Random("runs"),
				Targets: executor.Targets{Cases: store, Runners: runners(before)}})
			if err != nil {
				t.Fatalf("Open: %v", err)
			}
			if err := first.Run(context.Background(), decision("report-1")); !errors.Is(err, cases.BadTime) {
				t.Fatalf("Run on a clock at %v: %v, want cases.BadTime", wrong, err)
			}
			first.Close()
			if len(before.kinds()) > 0 {
				t.Errorf("a step it had no time for ran: %v", before.kinds())
			}

			after := &runner{}
			targets := executor.Targets{Cases: store, Runners: runners(after)}
			second := open(t, dir, clock, executor.Options{Targets: targets})
			if err := second.Resume(context.Background()); err != nil {
				t.Fatalf("Resume on a clock put right: %v", err)
			}
			second.Close()
			if got := after.kinds(); !equalKinds(got, decisionKinds) {
				t.Errorf("the resume ran %v, want %v", got, decisionKinds)
			}
			expectRun(t, timesOf(t, dir, clock, targets, "report-1"), decision("report-1"),
				slices.Repeat([]executor.StepTimes{stepAt(0, 0)}, len(decision("report-1").Steps)))
		})
	}
}

func TestOpenRefusesStartsAndEndsTheExecutorDoesntWrite(t *testing.T) {
	// The journal holds its header, line 1, and a run's plan, line 2, which a stop kept from starting its first
	// step; each case adds lines after them.
	second := fmt.Sprint(start.Unix())
	cases := []struct {
		name  string
		lines []string
		bad   int // the line Open refuses, or 0 for none
	}{
		{"a start and an end as the executor writes them", []string{
			`{"run":1,"started":0,"at":` + second + `}`, `{"run":1,"done":0,"at":` + second + `}`}, 0},
		{"an end with no start", []string{`{"run":1,"done":0,"at":` + second + `}`}, 3},
		{"a start before the step before it was done", []string{`{"run":1,"started":1,"at":` + second + `}`}, 3},
		{"a step started twice", []string{`{"run":1,"started":0,"at":` + second + `}`,
			`{"run":1,"started":0,"at":` + second + `}`}, 4},
		{"a start and an end on one line", []string{`{"run":1,"started":0,"done":0,"at":` + second + `}`}, 3},
		{"a start with no time", []string{`{"run":1,"started":0}`}, 3},
		{"an end with no time", []string{`{"run":1,"started":0,"at":` + second + `}`, `{"run":1,"done":0}`}, 4},
		{"a time before 1970", []string{`{"run":1,"started":0,"at":-1}`}, 3},
		{"a time past 2^53 − 1 seconds from it", []string{`{"run":1,"started":0,"at":9007199254740992}`}, 3},
		{"a plan with a time", []string{`{"run":2,"plan":` + planJSON(t, "report-2") + `,"at":` + second + `}`}, 3},
		{"a start and a failure as the executor writes them", []string{
			`{"run":1,"started":0,"at":` + second + `}`, `{"run":1,"failed":0,"at":` + second + `}`}, 0},
		{"a failure with no start", []string{`{"run":1,"failed":0,"at":` + second + `}`}, 3},
		{"a failure of a step after the one started", []string{`{"run":1,"started":0,"at":` + second + `}`,
			`{"run":1,"failed":1,"at":` + second + `}`}, 4},
		{"a failure and an end on one line", []string{`{"run":1,"started":0,"at":` + second + `}`,
			`{"run":1,"done":0,"failed":0,"at":` + second + `}`}, 4},
		{"a failure with no time", []string{`{"run":1,"started":0,"at":` + second + `}`, `{"run":1,"failed":0}`}, 4},
		{"a step of a run that failed", []string{`{"run":1,"started":0,"at":` + second + `}`,
			`{"run":1,"failed":0,"at":` + second + `}`, `{"run":1,"started":1,"at":` + second + `}`}, 5},
		{"a plan a member of staff ordered", []string{`{"run":2,"plan":` + planJSON(t, "report-2") +
			`,"by":"staff:7f3a"}`}, 0},
		{"a plan ordered by one who isn't staff", []string{`{"run":2,"plan":` + planJSON(t, "report-2") +
			`,"by":"system:rights"}`}, 3},
		{"a plan ordered by no one", []string{`{"run":2,"plan":` + planJSON(t, "report-2") + `,"by":""}`}, 3},
		{"a step's start with who ordered it", []string{`{"run":1,"started":0,"at":` + second +
			`,"by":"staff:7f3a"}`}, 3},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			clock := testkit.NewManualClock(start)
			dir := t.TempDir()
			ctx, crash := context.WithCancel(context.Background())
			defer crash()
			targets := executor.Targets{Runners: runners(&runner{})}
			first := open(t, dir, clock, executor.Options{Targets: targets,
				Files: &crashingFiles{Files: journal.SystemFiles(), at: 2, crash: crash}})
			if err := first.Run(ctx, labelPlan("report-1")); !errors.Is(err, context.Canceled) {
				t.Fatalf("Run stopped after its plan: %v", err)
			}
			first.Close()
			file, err := os.OpenFile(filepath.Join(dir, "runs"), os.O_APPEND|os.O_WRONLY, 0)
			if err != nil {
				t.Fatal(err)
			}
			if _, err := file.WriteString(strings.Join(c.lines, "\n") + "\n"); err != nil {
				t.Fatal(err)
			}
			if err := file.Close(); err != nil {
				t.Fatal(err)
			}

			e, err := executor.Open(executor.Options{Dir: dir, Name: "runs", Now: clock.Now, After: clock.After,
				Targets: targets})
			if c.bad == 0 {
				if err != nil {
					t.Fatalf("Open: %v", err)
				}
				e.Close()
				return
			}
			if !errors.Is(err, executor.ErrDamaged) || !strings.Contains(err.Error(), fmt.Sprintf("line %d:", c.bad)) {
				t.Errorf("Open: %v, want ErrDamaged at line %d", err, c.bad)
			}
		})
	}
}

// labelPlan is a plan of two steps for the case whose ID is id, both of kinds the runners take.
func labelPlan(id string) plans.Plan {
	return plans.Plan{Ticket: ticketOf(id), Why: reason, Steps: []plans.Step{
		{Kind: plans.KindLabel, Label: plans.LabelRemoved, Namespace: namespace, Events: []string{eventX}},
		{Kind: plans.KindNotifyReporter, Outcome: plans.OutcomeRemoved},
	}}
}

// planJSON is labelPlan's JSON for the case whose ID is id, as the journal writes a plan.
func planJSON(t *testing.T, id string) string {
	t.Helper()
	data, err := json.Marshal(labelPlan(id))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}
