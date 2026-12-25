package intake_test

import (
	"bytes"
	"context"
	"errors"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/contract/contracttest"
	"github.com/noidme-git/NamusKit/relay/intake"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// mined is event as a relay that asks for proof of work (NIP-13) has the reporter's device make it again: with a
// nonce tag, signed anew, so its ID and signature are new.
func mined(t *testing.T, event nostr.Event) nostr.Event {
	t.Helper()
	event.Tags = append(slices.Clone(event.Tags), []string{"nonce", "4711", "8"})
	return signed(t, event)
}

func TestTheSameReportAgainJoinsItsCase(t *testing.T) {
	ctx := context.Background()
	rumor := reportOn("report-1", "bicycle")
	tests := []struct {
		name string
		// first and again take the report, the first time and again.
		first, again func(t *testing.T, f *fixture) (intake.Result, error)
	}{
		{"wrapped again",
			func(t *testing.T, f *fixture) (intake.Result, error) {
				return f.intake.Wrap(ctx, wrapped(t, rumor), intake.Origin{})
			},
			func(t *testing.T, f *fixture) (intake.Result, error) {
				return f.intake.Wrap(ctx, wrapped(t, rumor), intake.Origin{})
			}},
		{"public, mined and signed again for a relay that asks for work",
			func(t *testing.T, f *fixture) (intake.Result, error) {
				return f.intake.Public(ctx, signed(t, rumor), intake.Origin{})
			},
			func(t *testing.T, f *fixture) (intake.Result, error) {
				return f.intake.Public(ctx, mined(t, rumor), intake.Origin{})
			}},
		{"wrapped, then made public by the same key",
			func(t *testing.T, f *fixture) (intake.Result, error) {
				return f.intake.Wrap(ctx, wrapped(t, rumor), intake.Origin{})
			},
			func(t *testing.T, f *fixture) (intake.Result, error) {
				return f.intake.Public(ctx, signed(t, rumor), intake.Origin{})
			}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			f := newFixture(t)
			first, err := test.first(t, f)
			if err != nil || first.Outcome != intake.Opened {
				t.Fatalf("first: outcome %q (%q), error %v; want opened", first.Outcome, first.Problem, err)
			}
			again, err := test.again(t, f)
			if err != nil {
				t.Fatal(err)
			}
			if again.Outcome != intake.Joined || again.Number != first.Number || again.Case.ID != "report-1" {
				t.Errorf("outcome %q (%q), number %s, case %q; want joined, %s", again.Outcome, again.Problem,
					again.Number, again.Case.ID, first.Number)
			}
			if len(f.cases.opened) != 1 || !slices.Equal(f.material.kinds(), oneReport) {
				t.Errorf("cases %v, material %q; want the first's alone", f.cases.opened, f.material.kinds())
			}
			if len(f.material.reads) != 1 || f.material.reads[0] != first.Number {
				t.Errorf("material read for %v; want the case's own, %s", f.material.reads, first.Number)
			}
		})
	}
}

func TestACollisionIsADuplicate(t *testing.T) {
	ctx := context.Background()
	differently := reportOn("report-1", "bicycle")
	differently.Content = "Asked me to pay twice"
	tests := []struct {
		name     string
		second   nostr.Event
		by       *contracttest.Mailbox
		isPublic bool
	}{
		{"the same ID, other words", differently, reporter, false},
		{"the same ID, another subject", reportOn("report-1", "chair"), reporter, false},
		{"the same ID, from another reporter", reportOn("report-1", "bicycle"), neighbour, false},
		{"the same ID, other words, made public", differently, nil, true},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			f := newFixture(t)
			if _, err := f.intake.Wrap(ctx, wrapped(t, reportOn("report-1", "bicycle")), intake.Origin{}); err != nil {
				t.Fatal(err)
			}
			var result intake.Result
			var err error
			if test.isPublic {
				result, err = f.intake.Public(ctx, signed(t, test.second), intake.Origin{})
			} else {
				result, err = f.intake.Wrap(ctx, wrappedBy(t, test.by, test.second), intake.Origin{})
			}
			if err != nil {
				t.Fatal(err)
			}
			if result.Outcome != intake.Refused || result.Problem != intake.Duplicate || result.Case.ID != "" {
				t.Errorf("outcome %q (%q), case %q; want refused (%q), with no case", result.Outcome, result.Problem,
					result.Case.ID, intake.Duplicate)
			}
			if len(f.cases.opened) != 1 || !slices.Equal(f.material.kinds(), oneReport) {
				t.Errorf("cases %v, material %q; want the first's alone", f.cases.opened, f.material.kinds())
			}
		})
	}
}

func TestAnotherIDUnderTheSameNumberIsADuplicate(t *testing.T) {
	ctx := context.Background()
	f := newFixture(t)
	number := cases.TicketNumberOf("report-1")
	f.cases.byNumber[number] = cases.Case{ID: "another-report", Kind: cases.Report}
	result, err := f.intake.Wrap(ctx, wrapped(t, reportOn("report-1", "bicycle")), intake.Origin{})
	if err != nil || result.Outcome != intake.Refused || result.Problem != intake.Duplicate {
		t.Errorf("outcome %q (%q), error %v; want refused (%q)", result.Outcome, result.Problem, err,
			intake.Duplicate)
	}
	draftNumber := cases.TicketNumberOf(draftID(t, blobDraft()))
	f.cases.byNumber[draftNumber] = cases.Case{ID: "another-draft", Kind: cases.Report}
	result, err = f.intake.Draft(ctx, blobDraft())
	if err != nil || result.Outcome != intake.Refused || result.Problem != intake.Duplicate {
		t.Errorf("draft: outcome %q (%q), error %v; want refused (%q)", result.Outcome, result.Problem, err,
			intake.Duplicate)
	}
	if len(f.cases.opened) != 0 || len(f.material.order) != 0 {
		t.Errorf("cases %v, material %v; want none", f.cases.opened, f.material.order)
	}
}

func TestTheSameDraftAgainJoinsItsCase(t *testing.T) {
	ctx := context.Background()
	f := newFixture(t)
	first, err := f.intake.Draft(ctx, blobDraft())
	if err != nil || first.Outcome != intake.Opened {
		t.Fatalf("first: outcome %q (%q), error %v; want opened", first.Outcome, first.Problem, err)
	}
	again, err := f.intake.Draft(ctx, blobDraft())
	if err != nil || again.Outcome != intake.Joined || again.Number != first.Number {
		t.Errorf("outcome %q (%q), number %s, error %v; want joined, %s", again.Outcome, again.Problem,
			again.Number, err, first.Number)
	}
	if len(f.cases.opened) != 1 {
		t.Errorf("cases %v; want the first's alone", f.cases.opened)
	}
}

func TestTheReportIsKeptWithItsProofs(t *testing.T) {
	ctx := context.Background()
	f := newFixture(t)
	rumor := withTags(reportOn("report-1", "bicycle"), append(reportOn("report-1", "bicycle").Tags,
		[]string{"evidence", "message", "message-1", "eyJpZCI6Im1lc3NhZ2UtMSJ9"},
		[]string{"evidence", "media", photo}, []string{"evidence", "link", "https://example.com/listing/7"})...)
	result, err := f.intake.Wrap(ctx, wrapped(t, rumor), intake.Origin{})
	if err != nil || result.Outcome != intake.Opened {
		t.Fatalf("outcome %q (%q), error %v; want opened", result.Outcome, result.Problem, err)
	}
	if len(result.Report.Evidence) != 3 || len(result.Case.Evidence) != 1 {
		t.Fatalf("report's evidence %d, case's %d; want 3, and the one record", len(result.Report.Evidence),
			len(result.Case.Evidence))
	}
	kept := f.material.kept[result.Case.Evidence[0]]
	if kept.kind != intake.ReportMaterial || !bytes.Equal(kept.data, jsonOf(asRumor(rumor))) {
		t.Errorf("kept %q: %s; want the report with its proofs as it came", kept.kind, kept.data)
	}
}

func TestACollisionWhenTheStoreFailsIsAnError(t *testing.T) {
	ctx := context.Background()
	rumor := reportOn("report-1", "bicycle")
	tests := []struct {
		name  string
		spoil func(f *fixture, first intake.Result)
	}{
		{"the sealed store is down", func(f *fixture, first intake.Result) {
			f.material.fail = errors.New("the sealed store is down")
		}},
		{"the record it keeps isn't a report", func(f *fixture, first intake.Result) {
			f.material.kept[first.Case.Evidence[0]] = piece{kind: intake.ReportMaterial, data: []byte(`{}`)}
		}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			f := newFixture(t)
			first, err := f.intake.Wrap(ctx, wrapped(t, rumor), intake.Origin{})
			if err != nil || first.Outcome != intake.Opened {
				t.Fatalf("first: outcome %q (%q), error %v; want opened", first.Outcome, first.Problem, err)
			}
			test.spoil(f, first)
			if again, err := f.intake.Wrap(ctx, wrapped(t, rumor), intake.Origin{}); err == nil {
				t.Errorf("outcome %q (%q), no error; want the error, never a refusal of a report whose case may be "+
					"open", again.Outcome, again.Problem)
			}
		})
	}
}

func TestNoReportTakesADraftsNumber(t *testing.T) {
	ctx := context.Background()
	hash := draftHash(t, blobDraft())
	tests := []struct {
		name string
		id   string
	}{
		{"a report under the draft's hash", hash},
		{"a report under the draft's hash, named as a draft", "draft:" + hash},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			f := newFixture(t)
			if _, err := f.intake.Wrap(ctx, wrapped(t, reportOn(test.id, "bicycle")), intake.Origin{}); err != nil {
				t.Fatal(err)
			}
			draft, err := f.intake.Draft(ctx, blobDraft())
			if err != nil || draft.Outcome != intake.Opened {
				t.Errorf("draft: outcome %q (%q), error %v; want opened", draft.Outcome, draft.Problem, err)
			}
		})
	}
}
