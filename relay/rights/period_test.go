package rights_test

import (
	"context"
	"errors"
	"maps"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/rights"
)

// day is a day, as the periods count them.
const day = 24 * time.Hour

// openedAt is when the requests in these tests open.
func openedAt() time.Time {
	return time.Unix(1_764_547_200, 0).UTC()
}

// request is a data-rights request, not yet opened, on the class Clocks gives a clock.
func request(id string) cases.Case {
	return cases.Case{ID: id, Kind: cases.Rights, Class: rights.Class}
}

func TestARightsRequestIsDueWhenItsPeriodEnds(t *testing.T) {
	tests := []struct {
		name  string
		table cases.Table
		want  time.Duration
	}{
		{"no table: the default period", nil, 30 * day},
		{"a table of other classes alone: the default period",
			cases.Table{"orders": {ResolveWithin: 3 * time.Hour}}, 30 * day},
		{"the operator's own period", cases.Table{rights.Class: {ResolveWithin: 45 * day, WarnBefore: 7 * day}},
			45 * day},
		{"the longest period", cases.Table{rights.Class: {ResolveWithin: 90 * day}}, 90 * day},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			table, err := rights.Clocks(test.table)
			if err != nil {
				t.Fatalf("Clocks: %v", err)
			}
			opened, err := cases.Open(request("request-1"), openedAt(), table)
			if err != nil {
				t.Fatalf("Open: %v", err)
			}
			if want := openedAt().Add(test.want); !opened.Due.Resolve.Equal(want) {
				t.Errorf("due to be resolved %v; want %v, when the period ends", opened.Due.Resolve, want)
			}
		})
	}
}

func TestClocksKeepTheOperatorsOtherClocksAndPoints(t *testing.T) {
	orders := cases.Clock{ResolveWithin: 3 * time.Hour, PageBefore: time.Hour}
	tests := []struct {
		name string
		own  cases.Clock
	}{
		{"a rights clock with points of its own",
			cases.Clock{AcknowledgeWithin: 2 * day, ResolveWithin: 45 * day, WarnBefore: 3 * day, PageBefore: 2 * day}},
		{"a rights clock with none: the default's aren't added", cases.Clock{ResolveWithin: 45 * day}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			table, err := rights.Clocks(cases.Table{"orders": orders, rights.Class: test.own})
			if err != nil {
				t.Fatalf("Clocks: %v", err)
			}
			want := cases.Table{"orders": orders, rights.Class: test.own}
			if !maps.Equal(table, want) {
				t.Errorf("Clocks = %v; want %v, unchanged", table, want)
			}
		})
	}
}

func TestClocksRefuseAPeriodPastTheLongest(t *testing.T) {
	tests := []struct {
		name  string
		clock cases.Clock
	}{
		{"a day past the longest", cases.Clock{ResolveWithin: 91 * day}},
		{"a second past the longest", cases.Clock{ResolveWithin: 90*day + time.Second}},
		{"no period: an acknowledgement alone", cases.Clock{AcknowledgeWithin: day}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			table, err := rights.Clocks(cases.Table{rights.Class: test.clock})
			if !errors.Is(err, rights.ErrPeriod) {
				t.Errorf("Clocks = %v, %v; want ErrPeriod", table, err)
			}
		})
	}
}

func TestClocksLeaveTheTableGivenAsItWas(t *testing.T) {
	given := cases.Table{"orders": {ResolveWithin: 3 * time.Hour}}
	if _, err := rights.Clocks(given); err != nil {
		t.Fatalf("Clocks: %v", err)
	}
	if _, added := given[rights.Class]; added || len(given) != 1 {
		t.Errorf("the table given became %v; want it as it was", given)
	}
}

func TestARequestWhoseCaseOpensOffItsPeriodFailsOnce(t *testing.T) {
	tests := []struct {
		name  string
		table cases.Table
	}{
		{"a case store with no clock for rights", cases.Table{"report": {ResolveWithin: day}}},
		{"a case store whose rights clock is past the longest period",
			cases.Table{rights.Class: {ResolveWithin: 91 * day}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			w := newExportWorld(t)
			w.cases.table = test.table // a store the program gave a table Clocks didn't make
			request := vanishRequest(t, thisRelay)
			_, vanishErr := w.rights.Vanish(context.Background(), request)
			_, exportErr := w.ask(t, "alice")
			if !errors.Is(vanishErr, rights.ErrPeriod) || !errors.Is(exportErr, rights.ErrPeriod) {
				t.Errorf("Vanish: %v; Export: %v; want ErrPeriod for both, whose cases opened off the period",
					vanishErr, exportErr)
			}
			if runs := len(w.relay.plansRun()); runs != 0 {
				t.Errorf("plans run: %d; want none for a request whose case opened off its period", runs)
			}

			w.clock.Advance(time.Second) // each request taken again, the export's with a credential of its own
			number, vanishErr := w.rights.Vanish(context.Background(), request)
			link, exportErr := w.ask(t, "alice")
			if vanishErr != nil || exportErr != nil || w.cases.get(number).State() != cases.Decided ||
				w.cases.get(link.Ticket).State() != cases.Decided {
				t.Errorf("taken again, Vanish: %v; Export: %v; want both carried out on the cases they opened, so "+
					"no request is stopped for good", vanishErr, exportErr)
			}
		})
	}
}

func TestARequestNotDecidedWithinItsPeriodIsWarnedPagedThenMissed(t *testing.T) {
	table, err := rights.Clocks(nil)
	if err != nil {
		t.Fatalf("Clocks: %v", err)
	}
	waiting, err := cases.Open(request("request-1"), openedAt(), table)
	if err != nil {
		t.Fatalf("Open: %v", err)
	}
	decided, err := cases.Open(request("request-2"), openedAt(), table)
	if err == nil {
		decided, err = decided.Move(cases.Acknowledged, openedAt().Add(day))
	}
	if err == nil {
		decided, err = decided.Move(cases.Decided, openedAt().Add(2*day))
	}
	if err != nil {
		t.Fatalf("deciding the second request: %v", err)
	}
	open, due := []cases.Case{waiting, decided}, openedAt().Add(30*day)
	steps := []struct {
		name string
		at   time.Time
		want cases.Level // none for no alert
	}{
		{"a second before the warning", due.Add(-7*day - time.Second), ""},
		{"a week before the period ends", due.Add(-7 * day), cases.Warn},
		{"a second before the page", due.Add(-day - time.Second), ""},
		{"a day before the period ends", due.Add(-day), cases.Page},
		{"a second before the period ends", due.Add(-time.Second), ""},
		{"as the period ends", due, cases.Missed},
	}
	var sent []cases.Alert
	for _, step := range steps {
		alerts := cases.Scan(step.at, open, table, sent)
		var want []cases.Alert
		if step.want != "" {
			want = []cases.Alert{{Number: cases.TicketNumberOf("request-1"), Class: rights.Class,
				Promise: cases.Resolution, Due: due, Level: step.want}}
		}
		if !slices.Equal(alerts, want) {
			t.Errorf("%s, alerts %+v; want %+v, for the undecided request alone", step.name, alerts, want)
		}
		sent = append(sent, alerts...)
	}
}
