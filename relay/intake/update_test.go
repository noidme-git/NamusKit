package intake_test

import (
	"context"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/contract/contracttest"
	"github.com/noidme-git/NamusKit/relay/intake"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// standardClock is the case store's clock for the standard class: acknowledged within a day, decided within 15.
var standardClock = cases.Table{"standard": {AcknowledgeWithin: 24 * time.Hour, ResolveWithin: 15 * 24 * time.Hour}}

// bicycleDigest is the record digest of reportOn("report-1", "bicycle"), worked out apart from this package: SHA-256
// over {"answers":{"links":[]},"creationDate":1800000000,"details":"Asked me to pay outside the app",
// "evidenceCount":0,"id":"report-1","reasonID":"scam","subjectKind":"item","v":1}.
const bicycleDigest = "2e8a26c7322c64052cc9ebd80b2c28a147f1c242e945bf519eddf2105b336baa"

// isUpdate reports whether got is want, its due time compared as a time.
func isUpdate(got, want intake.TicketUpdate) bool {
	return got.To == want.To && got.Number == want.Number && got.State == want.State && got.Due.Equal(want.Due) &&
		got.Digest == want.Digest
}

func TestAReportIsAcknowledgedAtOnce(t *testing.T) {
	ctx := context.Background()
	tests := []struct {
		name string
		take func(t *testing.T, f *fixture) (intake.Result, error)
	}{
		{"a wrap", func(t *testing.T, f *fixture) (intake.Result, error) {
			return f.intake.Wrap(ctx, wrapped(t, reportOn("report-1", "bicycle")), intake.Origin{})
		}},
		{"a public report", func(t *testing.T, f *fixture) (intake.Result, error) {
			return f.intake.Public(ctx, signed(t, reportOn("report-1", "bicycle")), intake.Origin{})
		}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			f := newFixture(t)
			f.cases.table = standardClock
			result, err := test.take(t, f)
			if err != nil || result.Outcome != intake.Opened {
				t.Fatalf("outcome %q (%q), error %v; want opened", result.Outcome, result.Problem, err)
			}
			want := intake.TicketUpdate{To: reporter.PublicKey(), Number: cases.TicketNumberOf("report-1"),
				State: cases.TicketAcknowledged, Due: start.Add(15 * 24 * time.Hour), Digest: bicycleDigest}
			if !isUpdate(result.Update, want) {
				t.Errorf("update %+v; want %+v", result.Update, want)
			}
		})
	}
}

func TestAnAcknowledgementOnNoClockPromisesNoDate(t *testing.T) {
	f := newFixture(t)
	result, err := f.intake.Wrap(context.Background(), wrapped(t, reportOn("report-1", "bicycle")), intake.Origin{})
	if err != nil || result.Outcome != intake.Opened {
		t.Fatalf("outcome %q (%q), error %v; want opened", result.Outcome, result.Problem, err)
	}
	if update := result.Update; !update.Due.IsZero() || update.To != reporter.PublicKey() ||
		update.State != cases.TicketAcknowledged {
		t.Errorf("update %+v; want an acknowledgement to the reporter with no due date", update)
	}
}

func TestAReportTakenAgainIsAcknowledgedUntilItsCaseMovesOn(t *testing.T) {
	ctx := context.Background()
	f := newFixture(t)
	f.cases.table = standardClock
	first, err := f.intake.Wrap(ctx, wrapped(t, reportOn("report-1", "bicycle")), intake.Origin{})
	if err != nil || first.Outcome != intake.Opened {
		t.Fatalf("first: outcome %q (%q), error %v; want opened", first.Outcome, first.Problem, err)
	}
	again, err := f.intake.Wrap(ctx, wrapped(t, reportOn("report-1", "bicycle")), intake.Origin{})
	if err != nil || again.Outcome != intake.Joined {
		t.Fatalf("again: outcome %q (%q), error %v; want joined", again.Outcome, again.Problem, err)
	}
	if !isUpdate(again.Update, first.Update) {
		t.Errorf("while received: update %+v; want the first's again, %+v", again.Update, first.Update)
	}
	acknowledged, err := first.Case.Move(cases.Acknowledged, start.Add(time.Minute))
	if err != nil {
		t.Fatal(err)
	}
	f.cases.byNumber[first.Number] = acknowledged
	later, err := f.intake.Wrap(ctx, wrapped(t, reportOn("report-1", "bicycle")), intake.Origin{})
	if err != nil || later.Outcome != intake.Joined {
		t.Fatalf("later: outcome %q (%q), error %v; want joined", later.Outcome, later.Problem, err)
	}
	if later.Update != (intake.TicketUpdate{}) {
		t.Errorf("once acknowledged: update %+v; want none, as the acknowledgement went", later.Update)
	}
}

// wrapOf takes rumor wrapped by the reporter to the report key.
func wrapOf(rumor nostr.Event) func(t *testing.T, f *fixture) (intake.Result, error) {
	return func(t *testing.T, f *fixture) (intake.Result, error) {
		return f.intake.Wrap(context.Background(), wrapped(t, rumor), intake.Origin{})
	}
}

func TestAReportWithNoCaseOfItsOwnFails(t *testing.T) {
	ctx := context.Background()
	chair := func(tags ...[]string) nostr.Event { return withTags(reportOn("report-2", "chair"), tags...) }
	address := []string{"a", "30402:" + seller + ":chair"}
	forged := signed(t, reportOn("report-2", "chair"))
	forged.Content = "something else"
	forged.ID = forged.ComputeID()
	tests := []struct {
		name   string
		change func(*intake.Options) // nil for none
		take   func(t *testing.T, f *fixture) (intake.Result, error)
		// to and id are the key the failed ticket's update goes to and the ID of its report; to is nil when no
		// update goes.
		to *contracttest.Mailbox
		id string
	}{
		{"a duplicate from another key", nil, func(t *testing.T, f *fixture) (intake.Result, error) {
			return f.intake.Wrap(ctx, wrappedBy(t, neighbour, reportOn("report-1", "chair")), intake.Origin{})
		}, neighbour, "report-1"},
		{"a repeat, under its own number", nil, wrapOf(reportOn("report-2", "bicycle")), reporter, "report-2"},
		{"a reason the catalogue doesn't give", nil,
			wrapOf(chair(address, []string{"p", seller}, []string{"reason", "spam"}, []string{"report", "report-2"})),
			reporter, "report-2"},
		{"a subject its reason isn't for", nil,
			wrapOf(chair([]string{"p", seller}, []string{"reason", "scam"}, []string{"report", "report-2"})), reporter,
			"report-2"},
		{"no reason", nil, wrapOf(chair(address, []string{"p", seller}, []string{"report", "report-2"})), reporter,
			"report-2"},
		{"an ID that isn't a plain name", nil, wrapOf(reportOn("report two", "chair")), reporter, "report two"},
		{"an ID a draft takes", nil, wrapOf(reportOn("draft:report-2", "chair")), reporter, "draft:report-2"},
		{"past the limits, taken again later",
			withLimits(intake.Limits{PerKey: intake.Pace{Burst: 1, Every: time.Hour}}),
			wrapOf(reportOn("report-2", "chair")), nil, ""},
		{"no ID", nil, wrapOf(chair(address, []string{"p", seller}, []string{"reason", "scam"})), nil, ""},
		{"not a report", nil, func(t *testing.T, f *fixture) (intake.Result, error) {
			chat := reportOn("report-2", "chair")
			chat.Kind = 14
			return wrapOf(chat)(t, f)
		}, nil, ""},
		{"a public report whose signature fails", nil, func(t *testing.T, f *fixture) (intake.Result, error) {
			return f.intake.Public(ctx, forged, intake.Origin{})
		}, nil, ""},
		{"a wrap made for another key", nil, func(t *testing.T, f *fixture) (intake.Result, error) {
			wrap, err := reporter.Wrap(ctx, reportOn("report-2", "chair"), seller)
			if err != nil {
				t.Fatal(err)
			}
			return f.intake.Wrap(ctx, wrap, intake.Origin{})
		}, nil, ""},
		{"a draft", nil, func(t *testing.T, f *fixture) (intake.Result, error) {
			return f.intake.Draft(ctx, blobDraft())
		}, nil, ""},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			var changes []func(*intake.Options)
			if test.change != nil {
				changes = append(changes, test.change)
			}
			f := newFixture(t, changes...)
			if first, err := wrapOf(reportOn("report-1", "bicycle"))(t, f); err != nil || first.Outcome != intake.Opened {
				t.Fatalf("first: outcome %q (%q), error %v; want opened", first.Outcome, first.Problem, err)
			}
			result, err := test.take(t, f)
			if err != nil {
				t.Fatal(err)
			}
			want := intake.TicketUpdate{}
			if test.to != nil {
				want = intake.TicketUpdate{To: test.to.PublicKey(), Number: cases.TicketNumberOf(test.id),
					State: intake.TicketFailed}
			}
			if !isUpdate(result.Update, want) {
				t.Errorf("outcome %q (%q): update %+v; want %+v", result.Outcome, result.Problem, result.Update, want)
			}
		})
	}
}

// The record is written as RFC 8785 writes JSON, so <, >, &, U+2028, U+2029 and DEL go into it as they are, where
// encoding/json would escape them; the kit's tickets area checks the rest of the record (TestRecordDigestVectors).
// The digest is worked out apart from this package, over {"answers":{"links":[]},"creationDate":1800000000,
// "details":"a<b>&c\u2028d\u2029e\u007f","evidenceCount":0,"id":"report-8","reasonID":"spam","subjectKind":"item",
// "v":1}, with each of those characters written as itself.
func TestTheRecordDigestWritesCharactersAsTheyAre(t *testing.T) {
	report := intake.Report{ID: "report-8", Reason: "spam", Subject: intake.Subject{Kind: intake.Item},
		Details: "a<b>&c\u2028d\u2029e\x7f", Created: time.Unix(1_800_000_000, 0).UTC()}
	const want = "4fd0845627711981f75ac9b8288aff681ce6a7cd446b72a48ad717c1b049987e"
	if got := report.RecordDigest(); got != want {
		t.Errorf("digest %s; want %s", got, want)
	}
}

func TestAnAcknowledgementCarriesTheDigestTheReportersDeviceWorksOut(t *testing.T) {
	ctx := context.Background()
	photoHash := "8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c"
	tests := []struct {
		name   string
		report nostr.Event
		want   string
	}{
		{"digest-item-with-devanagari-details", nostr.Event{CreatedAt: 1_800_000_000, Kind: intake.KindReport,
			Tags: [][]string{{"a", "30402:" + seller + ":bicycle"}, {"p", seller}, {"reason", "scam"},
				{"report", "report-2"}}, Content: "यह विज्ञापन नकली है"},
			"ff1214f1419afcdcd61ef8387279ea9a5592b665e8b0e120073b232ab74c00ad"},
		{"digest-media-in-an-item-on-behalf-with-contact", nostr.Event{CreatedAt: 1_800_000_600,
			Kind: intake.KindReport, Tags: [][]string{{"x", photoHash}, {"p", seller}, {"reason", "copyright"},
				{"report", "report-4"}, {"on-behalf", "true"}, {"contact", "a contact"},
				{"link", "https://example.com/a"}, {"link", "https://example.org/b?c=d&e=f"},
				{"evidence", "media", "photo-hash-1"}}, Content: "This photo is mine."},
			"911734e019b6bb1b06ecc10c4449acb8eea07c2c93aa92df2de67029eb00622a"},
	}
	withCopyright := func(o *intake.Options) {
		o.Catalogue = func() intake.Catalogue {
			catalogue := testCatalogue()
			catalogue.Reasons = append(catalogue.Reasons, intake.Reason{ID: "copyright", Title: "Copyright",
				Subjects: []intake.SubjectKind{intake.Media}, ClockID: "standard"})
			return catalogue
		}
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			f := newFixture(t, withCopyright)
			result, err := f.intake.Wrap(ctx, wrapped(t, test.report), intake.Origin{})
			if err != nil || result.Outcome != intake.Opened {
				t.Fatalf("outcome %q (%q), error %v; want opened", result.Outcome, result.Problem, err)
			}
			if result.Update.Digest != test.want {
				t.Errorf("digest %s; want %s", result.Update.Digest, test.want)
			}
		})
	}
}
