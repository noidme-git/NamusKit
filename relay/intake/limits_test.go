package intake_test

import (
	"context"
	"net/netip"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/contract/contracttest"
	"github.com/noidme-git/NamusKit/relay/intake"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// neighbour is another reporter, on another key.
var neighbour = contracttest.NewMailbox("neighbour", nil)

// withLimits sets an intake's limits.
func withLimits(limits intake.Limits) func(*intake.Options) {
	return func(o *intake.Options) { o.Limits = limits }
}

// near is RetryAfter's check: about want, as a rate a second rounds it up to the nanosecond.
func near(got, want time.Duration) bool {
	return got >= want && got < want+time.Millisecond
}

func TestTheLimitPerKey(t *testing.T) {
	ctx := context.Background()
	f := newFixture(t, withLimits(intake.Limits{PerKey: intake.Pace{Burst: 2, Every: time.Minute}}))
	for _, report := range []nostr.Event{reportOn("report-1", "bicycle"), reportOn("report-2", "chair")} {
		if result, err := f.intake.Wrap(ctx, wrapped(t, report), intake.Origin{}); err != nil ||
			result.Outcome != intake.Opened {
			t.Fatalf("outcome %q (%q), error %v; want opened", result.Outcome, result.Problem, err)
		}
	}
	third := wrapped(t, reportOn("report-3", "lamp"))
	result, err := f.intake.Wrap(ctx, third, intake.Origin{})
	if err != nil {
		t.Fatal(err)
	}
	if result.Problem != intake.RateLimited || !near(result.RetryAfter, time.Minute) {
		t.Errorf("outcome %q (%q), retry after %v; want refused (%q) for a minute", result.Outcome, result.Problem,
			result.RetryAfter, intake.RateLimited)
	}
	if len(f.cases.opened) != 2 || !slices.Equal(f.material.kinds(), slices.Concat(oneReport, oneReport)) {
		t.Errorf("cases %d, material %q; want the first two's alone", len(f.cases.opened), f.material.kinds())
	}
	f.clock.Advance(result.RetryAfter)
	if result, err := f.intake.Wrap(ctx, third, intake.Origin{}); err != nil || result.Outcome != intake.Opened {
		t.Errorf("after the wait: outcome %q (%q), error %v; want opened", result.Outcome, result.Problem, err)
	}
}

func TestTheLimitPerKeyCountsItsPublicReports(t *testing.T) {
	ctx := context.Background()
	f := newFixture(t, withLimits(intake.Limits{PerKey: intake.Pace{Burst: 1, Every: time.Hour}}))
	if result, err := f.intake.Wrap(ctx, wrapped(t, reportOn("report-1", "bicycle")), intake.Origin{}); err != nil ||
		result.Outcome != intake.Opened {
		t.Fatalf("outcome %q (%q), error %v; want opened", result.Outcome, result.Problem, err)
	}
	result, err := f.intake.Public(ctx, signed(t, reportOn("report-2", "chair")), intake.Origin{})
	if err != nil {
		t.Fatal(err)
	}
	if result.Outcome != intake.Refused || result.Problem != intake.RateLimited {
		t.Errorf("outcome %q (%q); want refused (%q): one key, whichever way it reports", result.Outcome,
			result.Problem, intake.RateLimited)
	}
}

func TestTheLimitsPerDeviceAndNetwork(t *testing.T) {
	ctx := context.Background()
	generous := intake.Pace{Burst: 100, Every: time.Second}
	once := intake.Pace{Burst: 1, Every: time.Hour}
	home := func(address string) intake.Origin { return intake.Origin{Network: netip.MustParseAddr(address)} }
	tests := []struct {
		name          string
		limits        intake.Limits
		first, second intake.Origin
		want          intake.Outcome
	}{
		{"two keys on one device", intake.Limits{PerKey: generous, PerDevice: once},
			intake.Origin{Device: "device-1"}, intake.Origin{Device: "device-1"}, intake.Refused},
		{"two devices", intake.Limits{PerKey: generous, PerDevice: once},
			intake.Origin{Device: "device-1"}, intake.Origin{Device: "device-2"}, intake.Opened},
		{"two keys in one home", intake.Limits{PerKey: generous, PerNetwork: once},
			home("2001:db8::1"), home("2001:db8::2"), intake.Refused},
		{"two homes", intake.Limits{PerKey: generous, PerNetwork: once},
			home("2001:db8::1"), home("2001:db8:0:1::1"), intake.Opened},
		{"one IPv4 address", intake.Limits{PerKey: generous, PerNetwork: once},
			home("192.0.2.7"), home("192.0.2.7"), intake.Refused},
		{"no limit per device", intake.Limits{PerKey: generous},
			intake.Origin{Device: "device-1"}, intake.Origin{Device: "device-1"}, intake.Opened},
		{"an origin the caller doesn't know", intake.Limits{PerKey: generous, PerDevice: once, PerNetwork: once},
			intake.Origin{}, intake.Origin{}, intake.Opened},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			f := newFixture(t, withLimits(test.limits))
			first, err := f.intake.Wrap(ctx, wrapped(t, reportOn("report-1", "bicycle")), test.first)
			if err != nil || first.Outcome != intake.Opened {
				t.Fatalf("first: outcome %q (%q), error %v; want opened", first.Outcome, first.Problem, err)
			}
			second, err := f.intake.Wrap(ctx, wrappedBy(t, neighbour, reportOn("report-2", "chair")), test.second)
			if err != nil {
				t.Fatal(err)
			}
			if second.Outcome != test.want {
				t.Errorf("second: outcome %q (%q); want %q", second.Outcome, second.Problem, test.want)
			}
			isLimited := second.Problem == intake.RateLimited && near(second.RetryAfter, time.Hour)
			if test.want == intake.Refused && !isLimited {
				t.Errorf("second: %q, retry after %v; want %q for an hour", second.Problem, second.RetryAfter,
					intake.RateLimited)
			}
		})
	}
}

func TestTheLimitsCountOnlyReportsTheCatalogueTakes(t *testing.T) {
	ctx := context.Background()
	f := newFixture(t, withLimits(intake.Limits{PerKey: intake.Pace{Burst: 1, Every: time.Hour}}))
	unknown := withTags(reportOn("report-1", "bicycle"), []string{"a", "30402:" + seller + ":bicycle"},
		[]string{"p", seller}, []string{"reason", "unlisted"}, []string{"report", "report-1"})
	if result, err := f.intake.Wrap(ctx, wrapped(t, unknown), intake.Origin{}); err != nil ||
		result.Problem != intake.UnknownReason {
		t.Fatalf("problem %q, error %v; want %q", result.Problem, err, intake.UnknownReason)
	}
	if result, err := f.intake.Wrap(ctx, wrapped(t, reportOn("report-2", "chair")), intake.Origin{}); err != nil ||
		result.Outcome != intake.Opened {
		t.Errorf("outcome %q (%q), error %v; want opened: the refused report spent nothing", result.Outcome,
			result.Problem, err)
	}
}

func TestDraftsAreNotLimited(t *testing.T) {
	ctx := context.Background()
	f := newFixture(t, withLimits(intake.Limits{PerKey: intake.Pace{Burst: 1, Every: time.Hour}}))
	for _, reason := range []string{"blob.report", "blob.scan", "blob.match"} {
		draft := blobDraft()
		draft.ReasonID = reason
		if result, err := f.intake.Draft(ctx, draft); err != nil || result.Outcome != intake.Opened {
			t.Errorf("%s: outcome %q (%q), error %v; want opened", reason, result.Outcome, result.Problem, err)
		}
	}
}
