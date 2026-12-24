package intake_test

import (
	"context"
	"errors"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/contract/contracttest"
	"github.com/noidme-git/NamusKit/relay/intake"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// forHarm is report with its reason harm.
func forHarm(report nostr.Event) nostr.Event {
	for index, tag := range report.Tags {
		if tag[0] == "reason" {
			report.Tags[index] = []string{"reason", "harm"}
		}
	}
	return report
}

func TestRepeatsJoinTheFirstCase(t *testing.T) {
	ctx := context.Background()
	tests := []struct {
		name   string
		by     *contracttest.Mailbox
		second nostr.Event
		after  time.Duration
		want   intake.Outcome
	}{
		{"the same subject and reason", reporter, reportOn("report-2", "bicycle"), time.Hour, intake.Repeated},
		{"at the window's end", reporter, reportOn("report-2", "bicycle"), 24*time.Hour - time.Second,
			intake.Repeated},
		{"a day after", reporter, reportOn("report-2", "bicycle"), 24 * time.Hour, intake.Opened},
		{"another reason", reporter, forHarm(reportOn("report-2", "bicycle")), time.Hour, intake.Opened},
		{"another subject", reporter, reportOn("report-2", "chair"), time.Hour, intake.Opened},
		{"another reporter", neighbour, reportOn("report-2", "bicycle"), time.Hour, intake.Opened},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			f := newFixture(t)
			first, err := f.intake.Wrap(ctx, wrapped(t, reportOn("report-1", "bicycle")), intake.Origin{})
			if err != nil || first.Outcome != intake.Opened {
				t.Fatalf("first: outcome %q (%q), error %v; want opened", first.Outcome, first.Problem, err)
			}
			f.clock.Advance(test.after)
			second, err := f.intake.Wrap(ctx, wrappedBy(t, test.by, test.second), intake.Origin{})
			if err != nil {
				t.Fatal(err)
			}
			if second.Outcome != test.want {
				t.Fatalf("second: outcome %q (%q); want %q", second.Outcome, second.Problem, test.want)
			}
			if test.want == intake.Opened {
				if len(f.cases.opened) != 2 || second.Number == first.Number {
					t.Errorf("cases %v, second's number %s; want a second case", f.cases.opened, second.Number)
				}
				return
			}
			if second.Number != first.Number || second.Case.ID != "report-1" || second.Report.ID != "report-2" {
				t.Errorf("second: number %s, case %q, report %q; want the first's case, %s", second.Number,
					second.Case.ID, second.Report.ID, first.Number)
			}
			if len(f.cases.opened) != 1 || !slices.Equal(f.material.kinds(), oneReport) {
				t.Errorf("cases %v, material %q; want the first's alone", f.cases.opened, f.material.kinds())
			}
		})
	}
}

func TestARepeatJoinsWhicheverWayItCame(t *testing.T) {
	ctx := context.Background()
	f := newFixture(t)
	first, err := f.intake.Wrap(ctx, wrapped(t, reportOn("report-1", "bicycle")), intake.Origin{})
	if err != nil || first.Outcome != intake.Opened {
		t.Fatalf("first: outcome %q (%q), error %v; want opened", first.Outcome, first.Problem, err)
	}
	second, err := f.intake.Public(ctx, signed(t, reportOn("report-2", "bicycle")), intake.Origin{})
	if err != nil || second.Outcome != intake.Repeated || second.Number != first.Number {
		t.Errorf("outcome %q (%q), number %s, error %v; want repeated, %s", second.Outcome, second.Problem,
			second.Number, err, first.Number)
	}
}

func TestRepeatsRememberTheMostRecentFirstReports(t *testing.T) {
	ctx := context.Background()
	f := newFixture(t, func(o *intake.Options) { o.Repeats = intake.Repeats{Most: 2} })
	for _, d := range []string{"bicycle", "chair", "lamp"} {
		if result, err := f.intake.Wrap(ctx, wrapped(t, reportOn("first-"+d, d)), intake.Origin{}); err != nil ||
			result.Outcome != intake.Opened {
			t.Fatalf("%s: outcome %q (%q), error %v; want opened", d, result.Outcome, result.Problem, err)
		}
	}
	for _, test := range []struct {
		d    string
		want intake.Outcome
	}{{"bicycle", intake.Opened}, {"lamp", intake.Repeated}} {
		result, err := f.intake.Wrap(ctx, wrapped(t, reportOn("again-"+test.d, test.d)), intake.Origin{})
		if err != nil || result.Outcome != test.want {
			t.Errorf("%s again: outcome %q (%q), error %v; want %q", test.d, result.Outcome, result.Problem, err,
				test.want)
		}
	}
}

func TestARepeatWhoseCaseIsGoneOpensOne(t *testing.T) {
	ctx := context.Background()
	f := newFixture(t)
	first, err := f.intake.Wrap(ctx, wrapped(t, reportOn("report-1", "bicycle")), intake.Origin{})
	if err != nil {
		t.Fatal(err)
	}
	delete(f.cases.byNumber, first.Number)
	second, err := f.intake.Wrap(ctx, wrapped(t, reportOn("report-2", "bicycle")), intake.Origin{})
	if err != nil || second.Outcome != intake.Opened || second.Case.ID != "report-2" {
		t.Errorf("outcome %q (%q), case %q, error %v; want a case of its own", second.Outcome, second.Problem,
			second.Case.ID, err)
	}
}

func TestARepeatWhenTheStoreFailsIsAnError(t *testing.T) {
	ctx := context.Background()
	f := newFixture(t)
	if _, err := f.intake.Wrap(ctx, wrapped(t, reportOn("report-1", "bicycle")), intake.Origin{}); err != nil {
		t.Fatal(err)
	}
	failure := errors.New("the case store is down")
	f.cases.fail = failure
	if _, err := f.intake.Wrap(ctx, wrapped(t, reportOn("report-2", "bicycle")), intake.Origin{}); !errors.Is(err,
		failure) {
		t.Errorf("error %v; want the store's", err)
	}
}
