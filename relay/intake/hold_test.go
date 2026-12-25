package intake_test

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/contract/contracttest"
	"github.com/noidme-git/NamusKit/relay/holds"
	"github.com/noidme-git/NamusKit/relay/intake"
)

// records is a fake intake.Records: what the operator's records say of keys and subjects, as the test sets them.
type records struct {
	firstSeen map[string]time.Time
	standing  map[string]bool
	areas     map[cases.Subject][]string
	asked     []string // the keys it was asked about, in order
	fail      error    // when set, every lookup fails with it
}

func newRecords() *records {
	return &records{firstSeen: map[string]time.Time{}, standing: map[string]bool{},
		areas: map[cases.Subject][]string{}}
}

func (r *records) FirstSeen(ctx context.Context, key string) (time.Time, error) {
	r.asked = append(r.asked, key)
	return r.firstSeen[key], r.fail
}

func (r *records) HasStanding(ctx context.Context, key string) (bool, error) {
	return r.standing[key], r.fail
}

func (r *records) Areas(ctx context.Context, subject cases.Subject) ([]string, error) {
	return r.areas[subject], r.fail
}

// withHolds sets an intake's hold rules, and the records they weigh reports by.
func withHolds(r *records, rules ...holds.Rule) func(*intake.Options) {
	return func(o *intake.Options) {
		o.HoldRules = func() holds.Rules { return rules }
		o.Records = r
	}
}

// itemOf is the subject of reportOn(id, d): the seller's item whose d tag is d.
func itemOf(d string) cases.Subject {
	return cases.Subject{Type: cases.SubjectAddress, Value: "30402:" + seller + ":" + d}
}

// attestedAs is where a report came from: a connection logged in as key's holder, from an attested device.
func attestedAs(key *contracttest.Mailbox) intake.Origin {
	return intake.Origin{AttestedKey: key.PublicKey()}
}

func TestNothingIsHeldWithoutRules(t *testing.T) {
	ctx := context.Background()
	f := newFixture(t)
	report, err := f.intake.Wrap(ctx, wrapped(t, forHarm(reportOn("report-1", "bicycle"))), intake.Origin{})
	if err != nil || report.Outcome != intake.Opened {
		t.Fatalf("outcome %q (%q), error %v; want opened", report.Outcome, report.Problem, err)
	}
	draft, err := f.intake.Draft(ctx, blobDraft())
	if err != nil || draft.Outcome != intake.Opened {
		t.Fatalf("draft: outcome %q (%q), error %v; want opened", draft.Outcome, draft.Problem, err)
	}
	for name, result := range map[string]intake.Result{"report": report, "draft": draft} {
		if result.Hold.Name != "" {
			t.Errorf("%s: held by %q; want no hold", name, result.Hold.Name)
		}
	}
}

func TestARuleOfNoReportersHoldsOnTheReportAlone(t *testing.T) {
	ctx := context.Background()
	urgent := holds.Rule{Name: "urgent", Reasons: []string{"harm"}, Queue: "officer"}
	blobs := holds.Rule{Name: "blobs", Classes: []string{"standard"}, Reasons: []string{"blob.report"}}
	tests := []struct {
		name string
		take func(t *testing.T, f *fixture) (intake.Result, error)
		want string
	}{
		{"a report for its reason", func(t *testing.T, f *fixture) (intake.Result, error) {
			return f.intake.Wrap(ctx, wrapped(t, forHarm(reportOn("report-1", "bicycle"))), intake.Origin{})
		}, "urgent"},
		{"a report for another reason", func(t *testing.T, f *fixture) (intake.Result, error) {
			return f.intake.Wrap(ctx, wrapped(t, reportOn("report-1", "bicycle")), intake.Origin{})
		}, ""},
		{"a draft for its reason and class", func(t *testing.T, f *fixture) (intake.Result, error) {
			return f.intake.Draft(ctx, blobDraft())
		}, "blobs"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			f := newFixture(t, withHolds(newRecords(), urgent, blobs))
			result, err := test.take(t, f)
			if err != nil || result.Outcome != intake.Opened {
				t.Fatalf("outcome %q (%q), error %v; want opened", result.Outcome, result.Problem, err)
			}
			if result.Hold.Name != test.want {
				t.Errorf("held by %q; want %q", result.Hold.Name, test.want)
			}
			if test.want == "urgent" && result.Hold.Queue != "officer" {
				t.Errorf("queue %q; want the rule's, officer", result.Hold.Queue)
			}
		})
	}
}

func TestARuleOfReportersCountsThoseWhoCount(t *testing.T) {
	ctx := context.Background()
	crowd := holds.Rule{Name: "crowd", Reasons: []string{"scam"}, Reporters: 2, Window: 24 * time.Hour,
		MinReporterAge: 7 * 24 * time.Hour}
	longAgo := start.Add(-30 * 24 * time.Hour)
	tests := []struct {
		name string
		// change changes the records, and gives where the second report came from and how long after the first.
		change func(r *records) (intake.Origin, time.Duration)
		want   string
	}{
		{"two attested reporters with keys old enough", func(r *records) (intake.Origin, time.Duration) {
			return attestedAs(neighbour), time.Hour
		}, "crowd"},
		{"a second reporter whose key is too new", func(r *records) (intake.Origin, time.Duration) {
			r.firstSeen[neighbour.PublicKey()] = start.Add(-24 * time.Hour)
			return attestedAs(neighbour), time.Hour
		}, ""},
		{"a second reporter whose key was never seen", func(r *records) (intake.Origin, time.Duration) {
			delete(r.firstSeen, neighbour.PublicKey())
			return attestedAs(neighbour), time.Hour
		}, ""},
		{"a second reporter not attested", func(r *records) (intake.Origin, time.Duration) {
			return intake.Origin{}, time.Hour
		}, ""},
		{"a second reporter logged in as someone else", func(r *records) (intake.Origin, time.Duration) {
			return attestedAs(reporter), time.Hour
		}, ""},
		{"a second report after the window", func(r *records) (intake.Origin, time.Duration) {
			return attestedAs(neighbour), 24 * time.Hour
		}, ""},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			r := newRecords()
			r.firstSeen[reporter.PublicKey()], r.firstSeen[neighbour.PublicKey()] = longAgo, longAgo
			f := newFixture(t, withHolds(r, crowd))
			first, err := f.intake.Wrap(ctx, wrapped(t, reportOn("report-1", "bicycle")), attestedAs(reporter))
			if err != nil || first.Outcome != intake.Opened || first.Hold.Name != "" {
				t.Fatalf("first: outcome %q (%q), held by %q, error %v; want opened, not held", first.Outcome,
					first.Problem, first.Hold.Name, err)
			}
			origin, after := test.change(r)
			f.clock.Advance(after)
			second, err := f.intake.Wrap(ctx, wrappedBy(t, neighbour, reportOn("report-2", "bicycle")), origin)
			if err != nil || second.Outcome != intake.Opened {
				t.Fatalf("second: outcome %q (%q), error %v; want opened", second.Outcome, second.Problem, err)
			}
			if second.Hold.Name != test.want {
				t.Errorf("second: held by %q; want %q", second.Hold.Name, test.want)
			}
		})
	}
}

func TestAReporterWithStandingHoldsAlone(t *testing.T) {
	ctx := context.Background()
	crowd := holds.Rule{Name: "crowd", Reasons: []string{"scam"}, Reporters: 3, Window: 24 * time.Hour,
		MinReporterAge: 7 * 24 * time.Hour}
	r := newRecords()
	r.standing[reporter.PublicKey()] = true
	f := newFixture(t, withHolds(r, crowd))
	result, err := f.intake.Wrap(ctx, wrapped(t, reportOn("report-1", "bicycle")), attestedAs(reporter))
	if err != nil || result.Outcome != intake.Opened {
		t.Fatalf("outcome %q (%q), error %v; want opened", result.Outcome, result.Problem, err)
	}
	if result.Hold.Name != "crowd" {
		t.Errorf("held by %q; want crowd", result.Hold.Name)
	}
}

func TestARuleOfAreasHoldsSubjectsThere(t *testing.T) {
	ctx := context.Background()
	nearby := holds.Rule{Name: "nearby", Reasons: []string{"scam"}, Areas: []string{"tdr1"}}
	r := newRecords()
	r.areas[itemOf("bicycle")] = []string{"tdr", "tdr1w", "tdr1wx"}
	r.areas[itemOf("chair")] = []string{"u4p", "u4pr"}
	f := newFixture(t, withHolds(r, nearby))
	for _, test := range []struct {
		d    string
		want string
	}{{"bicycle", "nearby"}, {"chair", ""}, {"lamp", ""}} {
		result, err := f.intake.Wrap(ctx, wrapped(t, reportOn("report-"+test.d, test.d)), intake.Origin{})
		if err != nil || result.Outcome != intake.Opened {
			t.Fatalf("%s: outcome %q (%q), error %v; want opened", test.d, result.Outcome, result.Problem, err)
		}
		if result.Hold.Name != test.want {
			t.Errorf("%s: held by %q; want %q", test.d, result.Hold.Name, test.want)
		}
	}
}

func TestAReportTakenAgainIsWeighedAgainUntilItsCaseIsHeld(t *testing.T) {
	ctx := context.Background()
	urgent := holds.Rule{Name: "urgent", Reasons: []string{"harm"}}
	f := newFixture(t, withHolds(newRecords(), urgent))
	rumor := forHarm(reportOn("report-1", "bicycle"))
	first, err := f.intake.Wrap(ctx, wrapped(t, rumor), intake.Origin{})
	if err != nil || first.Hold.Name != "urgent" {
		t.Fatalf("first: outcome %q (%q), held by %q, error %v; want held", first.Outcome, first.Problem,
			first.Hold.Name, err)
	}
	at := start
	for _, test := range []struct {
		to   cases.State
		want string
	}{{"", "urgent"}, {cases.Acknowledged, "urgent"}, {cases.Held, ""}} {
		if test.to != "" {
			at = at.Add(time.Minute)
			moved, err := f.cases.byNumber[first.Number].Move(test.to, at)
			if err != nil {
				t.Fatal(err)
			}
			f.cases.byNumber[first.Number] = moved
		}
		again, err := f.intake.Wrap(ctx, wrapped(t, rumor), intake.Origin{})
		if err != nil || again.Outcome != intake.Joined {
			t.Fatalf("after %q: outcome %q (%q), error %v; want joined", test.to, again.Outcome, again.Problem, err)
		}
		if again.Hold.Name != test.want {
			t.Errorf("after %q: held by %q; want %q", test.to, again.Hold.Name, test.want)
		}
	}
}

func TestADraftTakenAgainIsWeighedAgain(t *testing.T) {
	ctx := context.Background()
	blobs := holds.Rule{Name: "blobs", Classes: []string{"standard"}, Reasons: []string{"blob.report"}}
	f := newFixture(t, withHolds(newRecords(), blobs))
	if _, err := f.intake.Draft(ctx, blobDraft()); err != nil {
		t.Fatal(err)
	}
	again, err := f.intake.Draft(ctx, blobDraft())
	if err != nil || again.Outcome != intake.Joined {
		t.Fatalf("outcome %q (%q), error %v; want joined", again.Outcome, again.Problem, err)
	}
	if again.Hold.Name != "blobs" {
		t.Errorf("held by %q; want blobs, as when it opened", again.Hold.Name)
	}
}

func TestARepeatIsntWeighedAgain(t *testing.T) {
	ctx := context.Background()
	urgent := holds.Rule{Name: "urgent", Reasons: []string{"harm"}}
	f := newFixture(t, withHolds(newRecords(), urgent))
	if _, err := f.intake.Wrap(ctx, wrapped(t, forHarm(reportOn("report-1", "bicycle"))), intake.Origin{}); err != nil {
		t.Fatal(err)
	}
	repeat, err := f.intake.Wrap(ctx, wrapped(t, forHarm(reportOn("report-2", "bicycle"))), intake.Origin{})
	if err != nil || repeat.Outcome != intake.Repeated {
		t.Fatalf("outcome %q (%q), error %v; want repeated", repeat.Outcome, repeat.Problem, err)
	}
	if repeat.Hold.Name != "" {
		t.Errorf("held by %q; want none: the first report's case was weighed when it opened", repeat.Hold.Name)
	}
}

func TestRecordsThatFailAreAnErrorAndOpenNothing(t *testing.T) {
	ctx := context.Background()
	failure := errors.New("the records are down")
	r := newRecords()
	r.fail = failure
	f := newFixture(t, withHolds(r, holds.Rule{Name: "urgent", Reasons: []string{"harm"}}))
	if _, err := f.intake.Wrap(ctx, wrapped(t, forHarm(reportOn("report-1", "bicycle"))), intake.Origin{}); !errors.Is(err,
		failure) {
		t.Errorf("error %v; want the records'", err)
	}
	if _, err := f.intake.Draft(ctx, blobDraft()); !errors.Is(err, failure) {
		t.Errorf("draft: error %v; want the records'", err)
	}
	if len(f.cases.opened) != 0 || len(f.material.order) != 0 {
		t.Errorf("cases %v, material %v; want none, so the report is taken again whole", f.cases.opened,
			f.material.order)
	}
}
