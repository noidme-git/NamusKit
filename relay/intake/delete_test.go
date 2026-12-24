package intake_test

import (
	"context"
	"reflect"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/intake"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/plans"
)

// deleting is the step that deletes wrap from the relay.
func deleting(wrap nostr.Event) plans.Step {
	return plans.Step{Kind: plans.KindDeleteEvents, Events: []string{wrap.ID}}
}

// unopenable is a gift wrap to the report key that holds no seal, so the report key's mailbox can't open it, though
// its ID and signature are its own.
func unopenable(t *testing.T) nostr.Event {
	t.Helper()
	wrap, err := nostrtest.NewSigner("someone").Sign(context.Background(), nostr.Event{CreatedAt: 1_800_000_000,
		Kind: 1059, Tags: [][]string{{"p", reportKey.PublicKey()}}, Content: "not a seal"})
	if err != nil {
		t.Fatal(err)
	}
	return wrap
}

func TestAWrapIntakeIsDoneWithIsDeleted(t *testing.T) {
	ctx := context.Background()
	tests := []struct {
		name string
		// first is a report taken before the wrap, or nil for none.
		first func(t *testing.T) nostr.Event
		// wrap is the wrap taken.
		wrap func(t *testing.T) nostr.Event
		want intake.Outcome
		// isDeleted says intake is done with the wrap, so the relay keeps no copy.
		isDeleted bool
	}{
		{"one that opens a case", nil,
			func(t *testing.T) nostr.Event { return wrapped(t, reportOn("report-1", "bicycle")) }, intake.Opened, true},
		{"the same report again, which joins its case",
			func(t *testing.T) nostr.Event { return wrapped(t, reportOn("report-1", "bicycle")) },
			func(t *testing.T) nostr.Event { return wrapped(t, reportOn("report-1", "bicycle")) }, intake.Joined, true},
		{"a repeat",
			func(t *testing.T) nostr.Event { return wrapped(t, reportOn("report-1", "bicycle")) },
			func(t *testing.T) nostr.Event { return wrapped(t, reportOn("report-2", "bicycle")) }, intake.Repeated,
			true},
		{"one refused for good", nil, func(t *testing.T) nostr.Event {
			return wrapped(t, withTags(itemReport("report-1"), []string{"p", seller}, []string{"reason", "scam"},
				[]string{"report", "report-1"}))
		}, intake.Refused, true},
		{"a duplicate",
			func(t *testing.T) nostr.Event { return wrapped(t, reportOn("report-1", "bicycle")) },
			func(t *testing.T) nostr.Event { return wrapped(t, reportOn("report-1", "chair")) }, intake.Refused, true},
		{"one the report key's mailbox can't open", nil, unopenable, intake.Refused, true},
		{"one whose ID names another event", nil, func(t *testing.T) nostr.Event {
			wrap := wrapped(t, reportOn("report-1", "bicycle"))
			wrap.ID = signed(t, itemReport("another")).ID
			return wrap
		}, intake.Refused, false},
		{"one someone changed", nil, func(t *testing.T) nostr.Event {
			wrap := wrapped(t, reportOn("report-1", "bicycle"))
			wrap.Kind = 1
			return wrap
		}, intake.Refused, false},
		{"one made for another key", nil, func(t *testing.T) nostr.Event {
			wrap, err := reporter.Wrap(context.Background(), reportOn("report-1", "bicycle"), seller)
			if err != nil {
				t.Fatal(err)
			}
			return wrap
		}, intake.Refused, false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			f := newFixture(t)
			if test.first != nil {
				if _, err := f.intake.Wrap(ctx, test.first(t), intake.Origin{}); err != nil {
					t.Fatal(err)
				}
			}
			wrap := test.wrap(t)
			result, err := f.intake.Wrap(ctx, wrap, intake.Origin{})
			if err != nil {
				t.Fatal(err)
			}
			if result.Outcome != test.want {
				t.Fatalf("outcome %q (%q); want %q", result.Outcome, result.Problem, test.want)
			}
			want := plans.Step{}
			if test.isDeleted {
				want = deleting(wrap)
			}
			if !reflect.DeepEqual(result.Delete, want) {
				t.Errorf("delete %+v; want %+v", result.Delete, want)
			}
		})
	}
}

func TestAWrapPastTheLimitsStaysToBeTakenAgain(t *testing.T) {
	ctx := context.Background()
	f := newFixture(t, withLimits(intake.Limits{PerKey: intake.Pace{Burst: 1, Every: time.Hour}}))
	if _, err := f.intake.Wrap(ctx, wrapped(t, reportOn("report-1", "bicycle")), intake.Origin{}); err != nil {
		t.Fatal(err)
	}
	result, err := f.intake.Wrap(ctx, wrapped(t, reportOn("report-2", "chair")), intake.Origin{})
	if err != nil || result.Problem != intake.RateLimited {
		t.Fatalf("outcome %q (%q), error %v; want refused (%q)", result.Outcome, result.Problem, err,
			intake.RateLimited)
	}
	if !reflect.DeepEqual(result.Delete, plans.Step{}) {
		t.Errorf("delete %+v; want none, so it's taken again after %v", result.Delete, result.RetryAfter)
	}
}

func TestOnlyAWrapIsDeleted(t *testing.T) {
	ctx := context.Background()
	f := newFixture(t)
	public, err := f.intake.Public(ctx, signed(t, reportOn("report-1", "bicycle")), intake.Origin{})
	if err != nil || public.Outcome != intake.Opened {
		t.Fatalf("public: outcome %q (%q), error %v; want opened", public.Outcome, public.Problem, err)
	}
	draft, err := f.intake.Draft(ctx, blobDraft())
	if err != nil || draft.Outcome != intake.Opened {
		t.Fatalf("draft: outcome %q (%q), error %v; want opened", draft.Outcome, draft.Problem, err)
	}
	for name, result := range map[string]intake.Result{"public report": public, "draft": draft} {
		if !reflect.DeepEqual(result.Delete, plans.Step{}) {
			t.Errorf("%s: delete %+v; want none: the relay's own copy isn't intake's to delete", name,
				result.Delete)
		}
	}
}
