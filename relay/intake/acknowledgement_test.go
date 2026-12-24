package intake_test

import (
	"context"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/intake"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// standardClock is the case store's clock for the standard class: acknowledged within a day, decided within 15.
var standardClock = cases.Table{"standard": {AcknowledgeWithin: 24 * time.Hour, ResolveWithin: 15 * 24 * time.Hour}}

// bicycleDigest is the record digest of reportOn("report-1", "bicycle"), worked out apart from this package: SHA-256
// over {"answers":{"links":[]},"creationDate":1800000000,"details":"Asked me to pay outside the app",
// "evidenceCount":0,"id":"report-1","reasonID":"scam","subjectKind":"item","v":1}.
const bicycleDigest = "2e8a26c7322c64052cc9ebd80b2c28a147f1c242e945bf519eddf2105b336baa"

// isAcknowledgement reports whether got is want, its due time compared as a time.
func isAcknowledgement(got, want intake.Acknowledgement) bool {
	return got.To == want.To && got.Number == want.Number && got.Due.Equal(want.Due) && got.Digest == want.Digest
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
			want := intake.Acknowledgement{To: reporter.PublicKey(), Number: cases.TicketNumberOf("report-1"),
				Due: start.Add(15 * 24 * time.Hour), Digest: bicycleDigest}
			if !isAcknowledgement(result.Acknowledgement, want) {
				t.Errorf("acknowledgement %+v; want %+v", result.Acknowledgement, want)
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
	if !result.Acknowledgement.Due.IsZero() || result.Acknowledgement.To != reporter.PublicKey() {
		t.Errorf("acknowledgement %+v; want one to the reporter with no due date", result.Acknowledgement)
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
	if !isAcknowledgement(again.Acknowledgement, first.Acknowledgement) {
		t.Errorf("while received: acknowledgement %+v; want the first's again, %+v", again.Acknowledgement,
			first.Acknowledgement)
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
	if later.Acknowledgement != (intake.Acknowledgement{}) {
		t.Errorf("once acknowledged: acknowledgement %+v; want none", later.Acknowledgement)
	}
}

func TestOnlyAReportWithACaseOfItsOwnIsAcknowledged(t *testing.T) {
	ctx := context.Background()
	f := newFixture(t)
	if _, err := f.intake.Wrap(ctx, wrapped(t, reportOn("report-1", "bicycle")), intake.Origin{}); err != nil {
		t.Fatal(err)
	}
	repeat, err := f.intake.Wrap(ctx, wrapped(t, reportOn("report-2", "bicycle")), intake.Origin{})
	if err != nil || repeat.Outcome != intake.Repeated {
		t.Fatalf("repeat: outcome %q (%q), error %v; want repeated", repeat.Outcome, repeat.Problem, err)
	}
	duplicate, err := f.intake.Wrap(ctx, wrapped(t, reportOn("report-1", "chair")), intake.Origin{})
	if err != nil || duplicate.Problem != intake.Duplicate {
		t.Fatalf("duplicate: outcome %q (%q), error %v; want refused", duplicate.Outcome, duplicate.Problem, err)
	}
	draft, err := f.intake.Draft(ctx, blobDraft())
	if err != nil || draft.Outcome != intake.Opened {
		t.Fatalf("draft: outcome %q (%q), error %v; want opened", draft.Outcome, draft.Problem, err)
	}
	for name, result := range map[string]intake.Result{"repeat": repeat, "duplicate": duplicate, "draft": draft} {
		if result.Acknowledgement != (intake.Acknowledgement{}) {
			t.Errorf("%s: acknowledgement %+v; want none", name, result.Acknowledgement)
		}
	}
}

// The digests below are the kits' (relay-vectors/tickets.json, rule "digest", made by NamusKitModeration's
// TicketVectorTests), each named by its case, but for the last, worked out apart from this package.
func TestTheRecordDigestIsTheKits(t *testing.T) {
	created := time.Unix(1_800_000_000, 0).UTC()
	tests := []struct {
		name   string
		report intake.Report
		want   string
	}{
		{"digest-message-with-answers-and-evidence", intake.Report{ID: "report-1", Reason: "spam",
			Subject: intake.Subject{Kind: intake.Message}, Details: "It keeps sending the same link.", Created: created,
			Links: []string{"https://example.com/a"}, Evidence: []intake.Evidence{
				{Kind: intake.EvidenceMessage, ID: "message-1", Proof: []byte{1, 2, 3}},
				{Kind: intake.EvidenceLink, URL: "https://example.com/b"}}},
			"21e6c5cd6bf8059a4eaddaa0b0f2092ce6abe80bdd90b832f5fdb6a413d0175e"},
		{"digest-item-with-devanagari-details", intake.Report{ID: "report-2", Reason: "scam",
			Subject: intake.Subject{Kind: intake.Item}, Details: "यह विज्ञापन नकली है", Created: created},
			"ff1214f1419afcdcd61ef8387279ea9a5592b665e8b0e120073b232ab74c00ad"},
		{"digest-person-with-no-details", intake.Report{ID: "report-3", Reason: "impersonation",
			Subject: intake.Subject{Kind: intake.Person}, Created: created.Add(300 * time.Second)},
			"271897db2ac9d2cf92b66ad089fe46430b8a642e2489bf0c8d9d43b563abb9ad"},
		{"digest-media-in-an-item-on-behalf-with-contact", intake.Report{ID: "report-4", Reason: "copyright",
			Subject: intake.Subject{Kind: intake.Media}, Details: "This photo is mine.",
			Created: created.Add(600 * time.Second), OnBehalf: true, Contact: "a contact",
			Links:    []string{"https://example.com/a", "https://example.org/b?c=d&e=f"},
			Evidence: []intake.Evidence{{Kind: intake.EvidenceMedia, ID: "photo-hash-1"}}},
			"911734e019b6bb1b06ecc10c4449acb8eea07c2c93aa92df2de67029eb00622a"},
		{"digest-accent-as-one-character", intake.Report{ID: "report-5", Reason: "spam",
			Subject: intake.Subject{Kind: intake.Item}, Details: "Caf\u00e9", Created: created},
			"2c5f8a36938e335422b1a808028084180335614a8e98d3a35b81d79392a05d54"},
		{"digest-accent-typed-in-two-parts", intake.Report{ID: "report-5", Reason: "spam",
			Subject: intake.Subject{Kind: intake.Item}, Details: "Cafe\u0301", Created: created},
			"073f008f3e629ebd4cbde3cfccb526a90353a27043d5400afdd47b43954528ea"},
		{"digest-characters-json-escapes", intake.Report{ID: "report-6", Reason: "spam",
			Subject: intake.Subject{Kind: intake.Item}, Details: "Line one\nTab\there \"quoted\" back\\slash /slash \x01",
			Created: created}, "9e69961169a334f880cf88db6b204f368a0d11af141e08b401c38d3e8d7ec309"},
		{"digest-date-before-1970-is-0", intake.Report{ID: "report-7", Reason: "spam",
			Subject: intake.Subject{Kind: intake.Item}, Created: time.Unix(-5, 0).UTC()},
			"d91dc2dc9d9c4b678762abcd6f5e90cc24d225096279dffe824bd47e56d4a114"},
		// Characters JSON.stringify writes as they are, which encoding/json escapes: <, >, &, U+2028 and U+2029.
		{"characters written as they are", intake.Report{ID: "report-8", Reason: "spam",
			Subject: intake.Subject{Kind: intake.Item}, Details: "a<b>&c\u2028d\u2029e\x7f", Created: created},
			"4fd0845627711981f75ac9b8288aff681ce6a7cd446b72a48ad717c1b049987e"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := test.report.RecordDigest(); got != test.want {
				t.Errorf("digest %s; want %s", got, test.want)
			}
		})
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
			if result.Acknowledgement.Digest != test.want {
				t.Errorf("digest %s; want %s", result.Acknowledgement.Digest, test.want)
			}
		})
	}
}
