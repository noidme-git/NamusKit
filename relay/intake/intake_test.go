package intake_test

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"reflect"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/holds"
	"github.com/noidme-git/NamusKit/relay/intake"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// photo is the SHA-256 of a photo a blob server was told about.
const photo = "9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f"

// blobDraft is what a blob server writes down when someone reports a photo it holds.
func blobDraft() contract.TicketDraft {
	return contract.TicketDraft{
		Subject:  contract.Ref{Type: contract.RefBlob, Value: photo},
		ReasonID: "blob.report",
		Class:    "standard",
		Source:   "blob.server",
		At:       start,
	}
}

// draftID is the ID a draft's case takes: "draft:", then the SHA-256 of the draft's JSON, as the spool names it.
func draftID(t *testing.T, draft contract.TicketDraft) string {
	t.Helper()
	return "draft:" + draftHash(t, draft)
}

// draftHash is the SHA-256 of a draft's JSON, as the spool names the draft.
func draftHash(t *testing.T, draft contract.TicketDraft) string {
	t.Helper()
	data, err := draft.MarshalJSON()
	if err != nil {
		t.Fatal(err)
	}
	sum := sha256.Sum256(data)
	return hex.EncodeToString(sum[:])
}

func TestEachSourceOpensOneCase(t *testing.T) {
	ctx := context.Background()
	bicycle := cases.Subject{Type: cases.SubjectAddress, Value: "30402:" + seller + ":bicycle"}
	tests := []struct {
		name string
		take func(t *testing.T, f *fixture) (intake.Result, error)
		want cases.Case
		// kept is the report as the sealed store keeps it, or nil when the source keeps none.
		kept []byte
	}{
		{
			name: "a gift wrap to the report key",
			take: func(t *testing.T, f *fixture) (intake.Result, error) {
				return f.intake.Wrap(ctx, wrapped(t, itemReport("report-1")), intake.Origin{})
			},
			want: cases.Case{ID: "report-1", Kind: cases.Report, Subject: bicycle, Reason: "scam", Class: "standard"},
			kept: jsonOf(asRumor(itemReport("report-1"))),
		},
		{
			name: "a public report",
			take: func(t *testing.T, f *fixture) (intake.Result, error) {
				return f.intake.Public(ctx, signed(t, itemReport("report-2")), intake.Origin{})
			},
			want: cases.Case{ID: "report-2", Kind: cases.Report, Subject: bicycle, Reason: "scam", Class: "standard"},
			kept: jsonOf(signed(t, itemReport("report-2"))),
		},
		{
			name: "a draft from the spool",
			take: func(t *testing.T, f *fixture) (intake.Result, error) {
				return f.intake.Draft(ctx, blobDraft())
			},
			want: cases.Case{ID: draftID(t, blobDraft()), Kind: cases.Report,
				Subject: cases.Subject{Type: cases.SubjectBlob, Value: photo}, Reason: "blob.report", Class: "standard"},
		},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			f := newFixture(t)
			result, err := test.take(t, f)
			if err != nil {
				t.Fatal(err)
			}
			if result.Outcome != intake.Opened {
				t.Fatalf("outcome %q (%q); want opened", result.Outcome, result.Problem)
			}
			got := f.cases.only(t)
			if !reflect.DeepEqual(result.Case, got) || result.Number != cases.TicketNumberOf(test.want.ID) {
				t.Errorf("result %+v, %v; want the case the store holds, %+v", result.Case, result.Number, got)
			}
			if got.ID != test.want.ID || got.Kind != test.want.Kind || got.Subject != test.want.Subject ||
				got.Reason != test.want.Reason || got.Class != test.want.Class {
				t.Errorf("case %+v; want %+v", got, test.want)
			}
			if test.kept == nil {
				if len(got.Evidence) != 0 || got.Reporter != "" || len(f.material.order) != 0 {
					t.Errorf("evidence %v, reporter %q, material %v; want none", got.Evidence, got.Reporter,
						f.material.order)
				}
				return
			}
			if !slices.Equal(f.material.kinds(), oneReport) || len(got.Evidence) != 1 ||
				got.Evidence[0] != f.material.order[0] || got.Reporter != f.material.order[1] {
				t.Fatalf("evidence %v, reporter %q, material %q; want the report as its evidence, then its reporter",
					got.Evidence, got.Reporter, f.material.kinds())
			}
			kept := f.material.kept[got.Evidence[0]]
			if kept.kind != intake.ReportMaterial || !bytes.Equal(kept.data, test.kept) {
				t.Errorf("kept %q: %s; want %q: %s", kept.kind, kept.data, intake.ReportMaterial, test.kept)
			}
		})
	}
}

func TestEachSourceRefuses(t *testing.T) {
	ctx := context.Background()
	forged := signed(t, itemReport("report-1"))
	forged.Content = "something else"
	forged.ID = forged.ComputeID()
	tests := []struct {
		name string
		take func(t *testing.T, f *fixture) (intake.Result, error)
		want strict.Problem
	}{
		{"a wrap to another key", func(t *testing.T, f *fixture) (intake.Result, error) {
			wrap, err := reporter.Wrap(ctx, itemReport("report-1"), seller)
			if err != nil {
				t.Fatal(err)
			}
			return f.intake.Wrap(ctx, wrap, intake.Origin{})
		}, contract.NotForThisKey},
		{"a wrap that holds another kind", func(t *testing.T, f *fixture) (intake.Result, error) {
			chat := itemReport("report-1")
			chat.Kind = 14
			return f.intake.Wrap(ctx, wrapped(t, chat), intake.Origin{})
		}, intake.NotAReport},
		{"a public event of another kind", func(t *testing.T, f *fixture) (intake.Result, error) {
			note := itemReport("report-1")
			note.Kind = 1
			return f.intake.Public(ctx, signed(t, note), intake.Origin{})
		}, intake.NotAReport},
		{"a public report whose signature fails", func(t *testing.T, f *fixture) (intake.Result, error) {
			return f.intake.Public(ctx, forged, intake.Origin{})
		}, nostr.BadSignature},
		{"a report with no ID", func(t *testing.T, f *fixture) (intake.Result, error) {
			report := withTags(itemReport(""), []string{"a", "30402:" + seller + ":bicycle", "spam"},
				[]string{"p", seller}, []string{"reason", "scam"})
			return f.intake.Wrap(ctx, wrapped(t, report), intake.Origin{})
		}, intake.NoReportID},
		{"a report with no reason", func(t *testing.T, f *fixture) (intake.Result, error) {
			report := withTags(itemReport(""), []string{"a", "30402:" + seller + ":bicycle", "spam"},
				[]string{"p", seller}, []string{"report", "report-1"})
			return f.intake.Wrap(ctx, wrapped(t, report), intake.Origin{})
		}, intake.NoReason},
		{"a report whose ID isn't a plain name", func(t *testing.T, f *fixture) (intake.Result, error) {
			return f.intake.Wrap(ctx, wrapped(t, itemReport("my report, from home")), intake.Origin{})
		}, intake.NotPlainID},
		{"a report under a draft's name", func(t *testing.T, f *fixture) (intake.Result, error) {
			return f.intake.Wrap(ctx, wrapped(t, itemReport(draftID(t, blobDraft()))), intake.Origin{})
		}, intake.ReservedID},
		{"a report under a data-rights request's name", func(t *testing.T, f *fixture) (intake.Result, error) {
			return f.intake.Wrap(ctx, wrapped(t, itemReport("rights/vanish/"+photo)), intake.Origin{})
		}, intake.ReservedID},
		{"a public report under a data-rights request's name", func(t *testing.T, f *fixture) (intake.Result, error) {
			return f.intake.Public(ctx, signed(t, itemReport("rights/export/"+photo)), intake.Origin{})
		}, intake.ReservedID},
		{"a draft its contract refuses", func(t *testing.T, f *fixture) (intake.Result, error) {
			draft := blobDraft()
			draft.ReasonID = "Blob Report"
			return f.intake.Draft(ctx, draft)
		}, contract.BadName},
		{"a draft whose reason no case holds", func(t *testing.T, f *fixture) (intake.Result, error) {
			draft := blobDraft()
			draft.ReasonID = string(bytes.Repeat([]byte("a"), 129))
			return f.intake.Draft(ctx, draft)
		}, cases.BadIdentifier},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			f := newFixture(t)
			result, err := test.take(t, f)
			if err != nil {
				t.Fatal(err)
			}
			if result.Outcome != intake.Refused || result.Problem != test.want {
				t.Errorf("outcome %q (%q); want refused (%q)", result.Outcome, result.Problem, test.want)
			}
			if len(f.cases.opened) != 0 || len(f.material.order) != 0 {
				t.Errorf("cases %v, material %v; want none", f.cases.opened, f.material.order)
			}
		})
	}
}

func TestAStoreThatFailsIsAnError(t *testing.T) {
	failure := errors.New("the disk is full")
	f := newFixture(t)
	f.cases.fail = failure
	result, err := f.intake.Wrap(context.Background(), wrapped(t, itemReport("report-1")), intake.Origin{})
	if !errors.Is(err, failure) || result.Outcome != "" {
		t.Errorf("result %+v, error %v; want no result and the store's error", result, err)
	}
	ended, cancel := context.WithCancel(context.Background())
	cancel()
	if _, err := newFixture(t).intake.Draft(ended, blobDraft()); !errors.Is(err, context.Canceled) {
		t.Errorf("error %v; want the context's", err)
	}
}

func TestNewRefusesMissingOptions(t *testing.T) {
	tests := []struct {
		name   string
		change func(*intake.Options)
	}{
		{"no mailbox", func(o *intake.Options) { o.Mailbox = nil }},
		{"no catalogue", func(o *intake.Options) { o.Catalogue = nil }},
		{"no cases", func(o *intake.Options) { o.Cases = nil }},
		{"no material", func(o *intake.Options) { o.Material = nil }},
		{"no clock", func(o *intake.Options) { o.Now = nil }},
		{"no randomness", func(o *intake.Options) { o.Random = nil }},
		{"randomness that runs out", func(o *intake.Options) { o.Random = bytes.NewReader(make([]byte, 31)) }},
		{"no limit per key", func(o *intake.Options) { o.Limits.PerKey = intake.Pace{} }},
		{"a limit per key of no reports", func(o *intake.Options) { o.Limits.PerKey.Burst = 0 }},
		{"a limit per device that earns none", func(o *intake.Options) {
			o.Limits.PerDevice = intake.Pace{Burst: 5}
		}},
		{"a limit per network that earns them back in no time", func(o *intake.Options) {
			o.Limits.PerNetwork = intake.Pace{Burst: 5, Every: -time.Minute}
		}},
		{"a repeat window below zero", func(o *intake.Options) { o.Repeats.Window = -time.Hour }},
		{"repeats remembered below zero", func(o *intake.Options) { o.Repeats.Most = -1 }},
		{"evidence of fewer than no pieces", func(o *intake.Options) { o.Evidence.Pieces = -1 }},
		{"evidence of fewer than no bytes", func(o *intake.Options) { o.Evidence.Bytes = -1 }},
		{"hold rules without records", func(o *intake.Options) {
			o.HoldRules = func() holds.Rules { return nil }
		}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			f := newFixture(t)
			options := f.options()
			test.change(&options)
			if _, err := intake.New(options); !errors.Is(err, intake.ErrOptions) {
				t.Errorf("error %v; want ErrOptions", err)
			}
		})
	}
}

func TestNoReportIsTakenBeforeTheCatalogue(t *testing.T) {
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
			// catalogue is the zero Catalogue, as a program holds before it has read the operator's signed copy.
			var catalogue intake.Catalogue
			f := newFixture(t, withLimits(intake.Limits{PerKey: intake.Pace{Burst: 1, Every: time.Hour}}),
				func(o *intake.Options) { o.Catalogue = func() intake.Catalogue { return catalogue } })
			result, err := test.take(t, f)
			if !errors.Is(err, intake.ErrNoCatalogue) || !reflect.DeepEqual(result, intake.Result{}) {
				t.Errorf("result %+v, error %v; want no result, and ErrNoCatalogue, so it's taken again", result, err)
			}
			if len(f.cases.opened) != 0 || len(f.material.order) != 0 {
				t.Errorf("cases %v, material %v; want none", f.cases.opened, f.material.order)
			}
			catalogue = testCatalogue()
			if again, err := test.take(t, f); err != nil || again.Outcome != intake.Opened {
				t.Errorf("once the catalogue came: outcome %q (%q), error %v; want opened, as nothing was spent",
					again.Outcome, again.Problem, err)
			}
		})
	}
	f := newFixture(t, func(o *intake.Options) { o.Catalogue = func() intake.Catalogue { return intake.Catalogue{} } })
	if draft, err := f.intake.Draft(ctx, blobDraft()); err != nil || draft.Outcome != intake.Opened {
		t.Errorf("draft: outcome %q (%q), error %v; want opened: a draft's reason is the relay's own", draft.Outcome,
			draft.Problem, err)
	}
}

func TestTheReasonAndItsKindAreTheCatalogues(t *testing.T) {
	ctx := context.Background()
	person := withTags(itemReport("report-1"), []string{"p", seller}, []string{"reason", "scam"},
		[]string{"report", "report-1"})
	tests := []struct {
		name   string
		report nostr.Event
		want   strict.Problem
	}{
		{"a reason the catalogue doesn't give", withTags(itemReport("report-1"),
			[]string{"a", "30402:" + seller + ":bicycle"}, []string{"p", seller}, []string{"reason", "spam"},
			[]string{"report", "report-1"}), intake.UnknownReason},
		{"a reason it doesn't give for the subject's kind", person, intake.WrongSubject},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			f := newFixture(t)
			result, err := f.intake.Wrap(ctx, wrapped(t, test.report), intake.Origin{})
			if err != nil {
				t.Fatal(err)
			}
			if result.Outcome != intake.Refused || result.Problem != test.want {
				t.Errorf("outcome %q (%q); want refused (%q)", result.Outcome, result.Problem, test.want)
			}
			if len(f.cases.opened) != 0 || len(f.material.order) != 0 {
				t.Errorf("cases %v, material %v; want none", f.cases.opened, f.material.order)
			}
		})
	}
}
