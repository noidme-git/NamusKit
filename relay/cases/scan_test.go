package cases_test

import (
	"encoding/json"
	"reflect"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// openCase is a case of class opened at opened on the sample table.
func openCase(t *testing.T, id, class string, opened time.Time) cases.Case {
	t.Helper()
	c := newCase(class)
	c.ID = id
	opened2, err := cases.Open(c, opened, readTable(t, sampleTable))
	if err != nil {
		t.Fatalf("Open: %v", err)
	}
	return opened2
}

// moved is c moved through states, each a second after the last step.
func moved(t *testing.T, c cases.Case, states ...cases.State) cases.Case {
	t.Helper()
	for _, state := range states {
		next, err := c.Move(state, c.Trail[len(c.Trail)-1].At.Add(time.Second))
		if err != nil {
			t.Fatalf("Move(%s): %v", state, err)
		}
		c = next
	}
	return c
}

func TestScanWarnsThenPagesThenMisses(t *testing.T) {
	table := readTable(t, sampleTable)
	clock := testkit.NewManualClock(at(1_800_000_000))
	open := []cases.Case{moved(t, openCase(t, "report-1", "urgent", clock.Now()), cases.Acknowledged)}
	resolveBy := at(1_800_007_200) // two hours on: the urgent class's promise
	alert := func(level cases.Level) []cases.Alert {
		return []cases.Alert{{Number: cases.TicketNumberOf("report-1"), Class: "urgent", Promise: cases.Resolution,
			Due: resolveBy, Level: level}}
	}
	steps := []struct {
		advance time.Duration
		want    []cases.Alert
	}{
		{0, nil},
		{59*time.Minute + 59*time.Second, nil},
		{time.Second, alert(cases.Warn)}, // an hour before
		{29*time.Minute + 59*time.Second, alert(cases.Warn)},
		{time.Second, alert(cases.Page)}, // half an hour before
		{29*time.Minute + 59*time.Second, alert(cases.Page)},
		{time.Second, alert(cases.Missed)}, // at the due time
		{24 * time.Hour, alert(cases.Missed)},
	}
	for index, step := range steps {
		clock.Advance(step.advance)
		if got := cases.Scan(clock.Now(), open, table, nil); !reflect.DeepEqual(got, step.want) {
			t.Errorf("step %d, at %v: Scan =\n %v\nwant %v", index, clock.Now(), got, step.want)
		}
	}
}

func TestScanTellsEachPointOnce(t *testing.T) {
	table := readTable(t, sampleTable)
	clock := testkit.NewManualClock(at(1_800_000_000))
	open := []cases.Case{moved(t, openCase(t, "report-1", "urgent", clock.Now()), cases.Acknowledged)}
	resolveBy := at(1_800_007_200) // two hours on: the urgent class's promise
	alert := func(level cases.Level) []cases.Alert {
		return []cases.Alert{{Number: cases.TicketNumberOf("report-1"), Class: "urgent", Promise: cases.Resolution,
			Due: resolveBy, Level: level}}
	}
	steps := []struct {
		advance time.Duration
		want    []cases.Alert
	}{
		{time.Hour, alert(cases.Warn)}, // an hour before
		{time.Second, nil},
		{29*time.Minute + 59*time.Second, alert(cases.Page)}, // half an hour before
		{29*time.Minute + 59*time.Second, nil},
		{time.Second, alert(cases.Missed)}, // at the due time
		{24 * time.Hour, nil},
	}
	var sent []cases.Alert
	for index, step := range steps {
		clock.Advance(step.advance)
		got := cases.Scan(clock.Now(), open, table, sent)
		if !reflect.DeepEqual(got, step.want) {
			t.Errorf("step %d, at %v: Scan =\n %v\nwant %v", index, clock.Now(), got, step.want)
		}
		sent = append(sent, got...)
	}
}

func TestScanLeavesOutWhatWasSent(t *testing.T) {
	table := readTable(t, sampleTable)
	received := openCase(t, "report-2", "complaint", at(1_800_000_000))
	acknowledgeBy, resolveBy := at(1_800_086_400), at(1_800_604_800) // a day on, and a week
	alert := func(promise cases.Promise, due time.Time, level cases.Level) cases.Alert {
		return cases.Alert{Number: cases.TicketNumberOf("report-2"), Class: "complaint", Promise: promise, Due: due,
			Level: level}
	}
	warnAt := at(1_800_064_800) // six hours before the acknowledgement is due
	warning := alert(cases.Acknowledgement, acknowledgeBy, cases.Warn)
	anotherCase := warning
	anotherCase.Number = cases.TicketNumberOf("report-3")
	readBack := warning
	readBack.Due = acknowledgeBy.In(time.FixedZone("", 19800))
	tests := []struct {
		name string
		now  time.Time
		sent []cases.Alert
		want []cases.Alert
	}{
		{"nothing sent", warnAt, nil, []cases.Alert{warning}},
		{"the warning sent", warnAt, []cases.Alert{warning}, nil},
		{"the warning sent, its due time read back in another zone", warnAt, []cases.Alert{readBack}, nil},
		{"the warning sent for another case", warnAt, []cases.Alert{anotherCase}, []cases.Alert{warning}},
		{"the warning sent for the other promise", warnAt,
			[]cases.Alert{alert(cases.Resolution, acknowledgeBy, cases.Warn)}, []cases.Alert{warning}},
		{"a warning sent for another due time", warnAt,
			[]cases.Alert{alert(cases.Acknowledgement, acknowledgeBy.Add(-time.Hour), cases.Warn)},
			[]cases.Alert{warning}},
		{"a later point sent, as when a page's points have moved", warnAt,
			[]cases.Alert{alert(cases.Acknowledgement, acknowledgeBy, cases.Page)}, nil},
		{"an earlier point sent", acknowledgeBy, []cases.Alert{warning},
			[]cases.Alert{alert(cases.Acknowledgement, acknowledgeBy, cases.Missed)}},
		{"one promise's point sent, the other's told", resolveBy,
			[]cases.Alert{alert(cases.Acknowledgement, acknowledgeBy, cases.Missed)},
			[]cases.Alert{alert(cases.Resolution, resolveBy, cases.Missed)}},
		{"a point no clock has sent", warnAt,
			[]cases.Alert{alert(cases.Acknowledgement, acknowledgeBy, "due")}, []cases.Alert{warning}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got := cases.Scan(test.now, []cases.Case{received}, table, test.sent)
			if !reflect.DeepEqual(got, test.want) {
				t.Errorf("Scan =\n %v\nwant %v", got, test.want)
			}
		})
	}
}

func TestScanLeavesOutTheAlertsKeptAsJSON(t *testing.T) {
	table := readTable(t, sampleTable)
	open := []cases.Case{openCase(t, "report-2", "complaint", at(1_800_000_000))}
	warnAt := at(1_800_064_800) // six hours before the acknowledgement is due
	sent := cases.Scan(warnAt, open, table, nil)
	if len(sent) != 1 {
		t.Fatalf("Scan = %v, want one warning", sent)
	}
	// The alerts sent, as a worker keeps them across a restart: written and read back with encoding/json.
	kept, err := json.Marshal(sent)
	if err != nil {
		t.Fatalf("Marshal: %v", err)
	}
	var readBack []cases.Alert
	if err := json.Unmarshal(kept, &readBack); err != nil {
		t.Fatalf("Unmarshal(%s): %v", kept, err)
	}
	if got := cases.Scan(warnAt, open, table, readBack); got != nil {
		t.Errorf("Scan with the alerts kept as %s =\n %v\nwant nothing", kept, got)
	}
}

func TestScanFollowsEachPromise(t *testing.T) {
	table := readTable(t, sampleTable)
	opened := at(1_800_000_000)
	received := openCase(t, "report-2", "complaint", opened)
	acknowledgeBy, resolveBy := at(1_800_086_400), at(1_800_604_800) // a day on, and a week
	alert := func(promise cases.Promise, due time.Time, level cases.Level) cases.Alert {
		return cases.Alert{Number: cases.TicketNumberOf("report-2"), Class: "complaint", Promise: promise, Due: due,
			Level: level}
	}
	tests := []struct {
		name string
		c    cases.Case
		now  time.Time
		want []cases.Alert
	}{
		{"before a warning", received, at(1_800_064_799), nil},
		{"an acknowledgement coming", received, at(1_800_064_800),
			[]cases.Alert{alert(cases.Acknowledgement, acknowledgeBy, cases.Warn)}},
		{"an acknowledgement missed", received, acknowledgeBy,
			[]cases.Alert{alert(cases.Acknowledgement, acknowledgeBy, cases.Missed)}},
		{"both missed, the acknowledgement first", received, resolveBy, []cases.Alert{
			alert(cases.Acknowledgement, acknowledgeBy, cases.Missed), alert(cases.Resolution, resolveBy, cases.Missed)}},
		{"acknowledged", moved(t, received, cases.Acknowledged), at(1_800_583_200),
			[]cases.Alert{alert(cases.Resolution, resolveBy, cases.Warn)}},
		{"held, its resolution still running", moved(t, received, cases.Acknowledged, cases.Held), resolveBy,
			[]cases.Alert{alert(cases.Resolution, resolveBy, cases.Missed)}},
		{"reviewing", moved(t, received, cases.Acknowledged, cases.Reviewing), resolveBy,
			[]cases.Alert{alert(cases.Resolution, resolveBy, cases.Missed)}},
		{"decided", moved(t, received, cases.Acknowledged, cases.Decided), resolveBy, nil},
		{"appealed after its decision", moved(t, received, cases.Acknowledged, cases.Decided, cases.Reviewing),
			resolveBy, nil},
		{"closed", moved(t, received, cases.Acknowledged, cases.Decided, cases.Closed), resolveBy, nil},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := cases.Scan(test.now, []cases.Case{test.c}, table, nil); !reflect.DeepEqual(got, test.want) {
				t.Errorf("Scan =\n %v\nwant %v", got, test.want)
			}
		})
	}
}

func TestScanGivesEachCasesAlertsInTurn(t *testing.T) {
	table := readTable(t, sampleTable)
	opened := at(1_800_000_000)
	open := []cases.Case{
		openCase(t, "report-3", "answer-only", opened),
		openCase(t, "report-4", "urgent", opened),
		openCase(t, "report-5", "request", opened),
	}
	want := []cases.Alert{
		{Number: cases.TicketNumberOf("report-3"), Class: "answer-only", Promise: cases.Acknowledgement,
			Due: at(1_800_005_400), Level: cases.Missed},
		{Number: cases.TicketNumberOf("report-4"), Class: "urgent", Promise: cases.Resolution,
			Due: at(1_800_007_200), Level: cases.Page},
	}
	if got := cases.Scan(at(1_800_005_400), open, table, nil); !reflect.DeepEqual(got, want) {
		t.Errorf("Scan =\n %v\nwant %v", got, want)
	}
}

func TestUnkeptIsEachPromiseNotYetKept(t *testing.T) {
	opened := at(1_800_000_000)
	received := openCase(t, "report-2", "complaint", opened)
	acknowledge := cases.PromiseDue{Promise: cases.Acknowledgement, Due: at(1_800_086_400)} // a day on
	resolve := cases.PromiseDue{Promise: cases.Resolution, Due: at(1_800_604_800)}          // and a week
	noClock, err := cases.Open(newCase("complaint"), opened, nil)
	if err != nil {
		t.Fatalf("Open: %v", err)
	}
	tests := []struct {
		name string
		c    cases.Case
		want []cases.PromiseDue
	}{
		{"received, the acknowledgement first", received, []cases.PromiseDue{acknowledge, resolve}},
		{"acknowledged", moved(t, received, cases.Acknowledged), []cases.PromiseDue{resolve}},
		{"held, its resolution still running", moved(t, received, cases.Acknowledged, cases.Held),
			[]cases.PromiseDue{resolve}},
		{"reviewing", moved(t, received, cases.Acknowledged, cases.Reviewing), []cases.PromiseDue{resolve}},
		{"decided", moved(t, received, cases.Acknowledged, cases.Decided), nil},
		{"appealed after its decision", moved(t, received, cases.Acknowledged, cases.Decided, cases.Reviewing), nil},
		{"closed", moved(t, received, cases.Acknowledged, cases.Decided, cases.Closed), nil},
		{"on a clock that only resolves", openCase(t, "report-3", "urgent", opened),
			[]cases.PromiseDue{{Promise: cases.Resolution, Due: at(1_800_007_200)}}},
		{"on no clock", noClock, nil},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := test.c.Unkept(); !reflect.DeepEqual(got, test.want) {
				t.Errorf("Unkept = %v, want %v", got, test.want)
			}
		})
	}
}

func TestScanWithNoClock(t *testing.T) {
	opened := at(1_800_000_000)
	noClock, err := cases.Open(newCase("urgent"), opened, nil)
	if err != nil {
		t.Fatalf("Open: %v", err)
	}
	if got := cases.Scan(at(1_900_000_000), []cases.Case{noClock}, nil, nil); got != nil {
		t.Errorf("Scan of a case opened on an empty table: %v, want nothing", got)
	}
	// A promise made stands when the page's table no longer names its class: it's missed at its due time, with no
	// points to warn or page before it.
	promised := openCase(t, "report-1", "urgent", opened)
	if got := cases.Scan(at(1_800_007_199), []cases.Case{promised}, nil, nil); got != nil {
		t.Errorf("Scan before the due time, with no table: %v, want nothing", got)
	}
	want := []cases.Alert{{Number: cases.TicketNumberOf("report-1"), Class: "urgent", Promise: cases.Resolution,
		Due: at(1_800_007_200), Level: cases.Missed}}
	if got := cases.Scan(at(1_800_007_200), []cases.Case{promised}, nil, nil); !reflect.DeepEqual(got, want) {
		t.Errorf("Scan at the due time, with no table: %v, want %v", got, want)
	}
	if got := cases.Scan(opened, nil, nil, nil); got != nil {
		t.Errorf("Scan of no cases: %v, want nothing", got)
	}
	// A case with no class takes no clock's points, even from a table built with an unnamed class.
	classless := promised
	classless.Class = ""
	unnamed := cases.Table{"": {ResolveWithin: 2 * time.Hour, WarnBefore: time.Hour}}
	if got := cases.Scan(at(1_800_007_199), []cases.Case{classless}, unnamed, nil); got != nil {
		t.Errorf("Scan of a case with no class before its due time: %v, want nothing", got)
	}
}

func TestAlertsAreNamed(t *testing.T) {
	levels := []cases.Level{cases.Warn, cases.Page, cases.Missed}
	promises := []cases.Promise{cases.Acknowledgement, cases.Resolution}
	if !reflect.DeepEqual(levels, []cases.Level{"warn", "page", "missed"}) ||
		!reflect.DeepEqual(promises, []cases.Promise{"acknowledgement", "resolution"}) {
		t.Errorf("levels %q, promises %q", levels, promises)
	}
}
