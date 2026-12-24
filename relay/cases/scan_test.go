package cases_test

import (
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
		if got := cases.Scan(clock.Now(), open, table); !reflect.DeepEqual(got, step.want) {
			t.Errorf("step %d, at %v: Scan =\n %v\nwant %v", index, clock.Now(), got, step.want)
		}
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
			if got := cases.Scan(test.now, []cases.Case{test.c}, table); !reflect.DeepEqual(got, test.want) {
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
	if got := cases.Scan(at(1_800_005_400), open, table); !reflect.DeepEqual(got, want) {
		t.Errorf("Scan =\n %v\nwant %v", got, want)
	}
}

func TestScanWithNoClock(t *testing.T) {
	opened := at(1_800_000_000)
	noClock, err := cases.Open(newCase("urgent"), opened, nil)
	if err != nil {
		t.Fatalf("Open: %v", err)
	}
	if got := cases.Scan(at(1_900_000_000), []cases.Case{noClock}, nil); got != nil {
		t.Errorf("Scan of a case opened on an empty table: %v, want nothing", got)
	}
	// A promise made stands when the page's table no longer names its class: it's missed at its due time, with no
	// points to warn or page before it.
	promised := openCase(t, "report-1", "urgent", opened)
	if got := cases.Scan(at(1_800_007_199), []cases.Case{promised}, nil); got != nil {
		t.Errorf("Scan before the due time, with no table: %v, want nothing", got)
	}
	want := []cases.Alert{{Number: cases.TicketNumberOf("report-1"), Class: "urgent", Promise: cases.Resolution,
		Due: at(1_800_007_200), Level: cases.Missed}}
	if got := cases.Scan(at(1_800_007_200), []cases.Case{promised}, nil); !reflect.DeepEqual(got, want) {
		t.Errorf("Scan at the due time, with no table: %v, want %v", got, want)
	}
	if got := cases.Scan(opened, nil, nil); got != nil {
		t.Errorf("Scan of no cases: %v, want nothing", got)
	}
	// A case with no class takes no clock's points, even from a table built with an unnamed class.
	classless := promised
	classless.Class = ""
	unnamed := cases.Table{"": {ResolveWithin: 2 * time.Hour, WarnBefore: time.Hour}}
	if got := cases.Scan(at(1_800_007_199), []cases.Case{classless}, unnamed); got != nil {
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
