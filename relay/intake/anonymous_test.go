package intake_test

import (
	"context"
	"encoding/json"
	"errors"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/holds"
	"github.com/noidme-git/NamusKit/relay/intake"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// oneTimeKey is a key a reporter's device made for one report alone, as it seals a report for an anonymous reason.
var oneTimeKey = testMailbox("one-time key")

// withAnonymousReason adds an anonymous reason to an intake's catalogue: unsafe, for every kind of subject, on the
// urgent clock.
func withAnonymousReason(o *intake.Options) {
	o.Catalogue = func() intake.Catalogue {
		catalogue := testCatalogue()
		catalogue.Reasons = append(catalogue.Reasons, intake.Reason{ID: "unsafe", Title: "Unsafe", ClockID: "urgent",
			Anonymous: true, Subjects: []intake.SubjectKind{intake.Person, intake.Item, intake.Message, intake.Media}})
		return catalogue
	}
}

// forUnsafe is report made for the anonymous reason, unsafe.
func forUnsafe(report nostr.Event) nostr.Event {
	for index, tag := range report.Tags {
		if tag[0] == "reason" {
			report.Tags[index] = []string{"reason", "unsafe"}
		}
	}
	return report
}

// reporterOf is the reporter material the store keeps under ref, read as ParseReporter reads it.
func reporterOf(t *testing.T, f *fixture, ref cases.SealedRef) intake.Reporter {
	t.Helper()
	kept, found := f.material.kept[ref]
	if !found || kept.kind != intake.ReporterMaterial {
		t.Fatalf("the case's reporter %q references %q; want the reporter's material", ref, kept.kind)
	}
	got, err := intake.ParseReporter(kept.data)
	if err != nil {
		t.Fatalf("ParseReporter(%s): %v", kept.data, err)
	}
	return got
}

func TestAnAnonymousReasonKeepsNoReporter(t *testing.T) {
	ctx := context.Background()
	oneTimeSigner := nostrtest.NewSigner("one-time key")
	tests := []struct {
		name string
		take func(t *testing.T, f *fixture) (intake.Result, error)
		// from is the key the report came from, which its acknowledgement goes to.
		from string
	}{
		{"a gift wrap sealed by a one-time key", func(t *testing.T, f *fixture) (intake.Result, error) {
			return f.intake.Wrap(ctx, wrappedBy(t, oneTimeKey, forUnsafe(reportOn("report-1", "bicycle"))),
				attestedAs(oneTimeKey))
		}, oneTimeKey.PublicKey()},
		{"a public report", func(t *testing.T, f *fixture) (intake.Result, error) {
			report, err := oneTimeSigner.Sign(ctx, forUnsafe(reportOn("report-1", "bicycle")))
			if err != nil {
				t.Fatal(err)
			}
			return f.intake.Public(ctx, report, attestedAs(oneTimeKey))
		}, oneTimeSigner.PublicKey()},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			r := newRecords()
			r.firstSeen[test.from] = start.Add(-30 * 24 * time.Hour)
			alone := holds.Rule{Name: "alone", Reasons: []string{"unsafe"}, Reporters: 1, Window: 24 * time.Hour}
			f := newFixture(t, withAnonymousReason, withHolds(r, alone))
			result, err := test.take(t, f)
			if err != nil || result.Outcome != intake.Opened {
				t.Fatalf("outcome %q (%q), error %v; want opened", result.Outcome, result.Problem, err)
			}
			if got := f.cases.only(t); got.Reporter != "" {
				t.Errorf("the case's reporter %q; want none", got.Reporter)
			}
			if got := f.material.kinds(); !slices.Equal(got, []string{intake.ReportMaterial}) {
				t.Errorf("material kept %q; want the report alone, and no reporter", got)
			}
			if len(r.asked) != 0 {
				t.Errorf("the records were asked about %d keys; want none", len(r.asked))
			}
			if result.Hold.Name != "" {
				t.Errorf("held by %q; want none: no reporter is weighed, so none counts", result.Hold.Name)
			}
			if result.Update.To != test.from || result.Update.State != cases.TicketAcknowledged {
				t.Errorf("update %+v; want an acknowledgement to the key the report came from, %q", result.Update,
					test.from)
			}
		})
	}
}

func TestAnAnonymousReportRepeatsNone(t *testing.T) {
	ctx := context.Background()
	f := newFixture(t, withAnonymousReason)
	for _, id := range []string{"report-1", "report-2"} {
		result, err := f.intake.Wrap(ctx, wrappedBy(t, oneTimeKey, forUnsafe(reportOn(id, "bicycle"))),
			intake.Origin{})
		if err != nil || result.Outcome != intake.Opened {
			t.Fatalf("%s: outcome %q (%q), error %v; want opened: no reporter is remembered", id, result.Outcome,
				result.Problem, err)
		}
	}
}

func TestAContactOnAnAnonymousReasonIsRefused(t *testing.T) {
	ctx := context.Background()
	f := newFixture(t, withAnonymousReason)
	report := forUnsafe(reportOn("report-1", "bicycle"))
	report.Tags = append(report.Tags, []string{"contact", "a contact"})
	result, err := f.intake.Wrap(ctx, wrappedBy(t, oneTimeKey, report), intake.Origin{})
	if err != nil || result.Outcome != intake.Refused || result.Problem != intake.ContactOnAnonymous {
		t.Fatalf("outcome %q (%q), error %v; want refused with ContactOnAnonymous", result.Outcome, result.Problem,
			err)
	}
	if len(f.cases.opened) != 0 || len(f.material.order) != 0 {
		t.Errorf("cases %v, material %v; want none, so the contact is kept nowhere", f.cases.opened,
			f.material.order)
	}
	if result.Delete.Kind == "" {
		t.Error("no step deletes the wrap; want it deleted, so the relay keeps no copy of the contact")
	}
	want := intake.TicketUpdate{To: oneTimeKey.PublicKey(), Number: cases.TicketNumberOf("report-1"),
		State: intake.TicketFailed}
	if !isUpdate(result.Update, want) {
		t.Errorf("update %+v; want %+v: the ticket fails, told to the key the report came from", result.Update, want)
	}
}

func TestANamedReasonKeepsItsReporterSealed(t *testing.T) {
	ctx := context.Background()
	withContact := reportOn("report-1", "bicycle")
	withContact.Tags = append(withContact.Tags, []string{"contact", "a contact"})
	tests := []struct {
		name string
		take func(t *testing.T, f *fixture) (intake.Result, error)
		want intake.Reporter
	}{
		{"a gift wrap", func(t *testing.T, f *fixture) (intake.Result, error) {
			return f.intake.Wrap(ctx, wrapped(t, reportOn("report-1", "bicycle")), intake.Origin{})
		}, intake.Reporter{Key: reporter.PublicKey()}},
		{"a gift wrap with a contact", func(t *testing.T, f *fixture) (intake.Result, error) {
			return f.intake.Wrap(ctx, wrapped(t, withContact), intake.Origin{})
		}, intake.Reporter{Key: reporter.PublicKey(), Contact: "a contact"}},
		{"a public report", func(t *testing.T, f *fixture) (intake.Result, error) {
			return f.intake.Public(ctx, signed(t, reportOn("report-1", "bicycle")), intake.Origin{})
		}, intake.Reporter{Key: reporterSigner.PublicKey()}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			f := newFixture(t)
			result, err := test.take(t, f)
			if err != nil || result.Outcome != intake.Opened {
				t.Fatalf("outcome %q (%q), error %v; want opened", result.Outcome, result.Problem, err)
			}
			if got := reporterOf(t, f, f.cases.only(t).Reporter); got != test.want {
				t.Errorf("reporter %+v; want %+v", got, test.want)
			}
		})
	}
}

func TestParseReporter(t *testing.T) {
	key := reporter.PublicKey()
	read := []struct {
		name string
		raw  string
		want intake.Reporter
	}{
		{"a key", `{"key":"` + key + `"}`, intake.Reporter{Key: key}},
		{"a key and a contact", `{"key":"` + key + `","contact":"a contact"}`,
			intake.Reporter{Key: key, Contact: "a contact"}},
		{"a contact alone", `{"contact":"a contact"}`, intake.Reporter{Contact: "a contact"}},
	}
	for _, test := range read {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParseReporter", []byte(test.raw))
			got, err := intake.ParseReporter([]byte(test.raw))
			if err != nil || got != test.want {
				t.Fatalf("ParseReporter(%s) = %+v, %v; want %+v", test.raw, got, err, test.want)
			}
			written, err := json.Marshal(got)
			if err != nil {
				t.Fatal(err)
			}
			again, err := intake.ParseReporter(written)
			if err != nil || again != got {
				t.Errorf("read back from %s: %+v, %v; want %+v", written, again, err, got)
			}
		})
	}
	refused := []struct {
		name string
		raw  string
		want strict.Problem
	}{
		{"no way to reach them", `{}`, intake.NoReporter},
		{"an empty key and contact", `{"key":"","contact":""}`, intake.NoReporter},
		{"a key that isn't one", `{"key":"ABC"}`, nostr.NotLowercaseHex},
		{"a key of capitals", `{"key":"` + upper(key) + `"}`, nostr.NotLowercaseHex},
		{"a key it doesn't know", `{"key":"` + key + `","name":"someone"}`, strict.UnknownKey},
		{"not an object", `["` + key + `"]`, strict.WrongType},
	}
	for _, test := range refused {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParseReporter", []byte(test.raw))
			_, err := intake.ParseReporter([]byte(test.raw))
			var refusals strict.Errors
			if !errors.As(err, &refusals) || len(refusals) == 0 || refusals[0].Problem != test.want {
				t.Errorf("ParseReporter(%s): %v; want %q", test.raw, err, test.want)
			}
		})
	}
}

// upper is text with its ASCII letters in capitals.
func upper(text string) string {
	written := []byte(text)
	for index, c := range written {
		if 'a' <= c && c <= 'z' {
			written[index] = c - 'a' + 'A'
		}
	}
	return string(written)
}
