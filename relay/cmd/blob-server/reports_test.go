package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/netip"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// TestReportsArePacedByNetwork: a namespace takes as many reports from a home's network, its /64, and from a site's,
// its /48, as their paces let it, and counts each before it reads the report: one past either pace is refused with
// 429 and how long to wait, and drafts nothing, while another network still reports; a pace refills on the clock;
// and one signed report sent again counts again, as it drafts again. The reports come a millisecond apart, so each
// that passes drafts anew, as a draft is dated when it's written.
func TestReportsArePacedByNetwork(t *testing.T) {
	p := publicImages()
	p.ReportPace = reportPaceProfile{Net64: paceProfile{Burst: 2, Every: config.Duration(time.Minute)},
		Net48: paceProfile{Burst: 3, Every: config.Duration(time.Minute)}}
	f := newFixture(t, p)
	sp := f.only()
	raw := reportOf(t, bob, sp.hold(t, photo(t, 6), "image/jpeg", alice.PublicKey(), nil))
	steps := []struct {
		name    string
		advance time.Duration // how far the clock moves before the report
		from    string
		status  int
		drafts  int // the drafts in the spool once it's answered
	}{
		{"a home's first report", time.Millisecond, "2001:db8:1:1::5", http.StatusNoContent, 1},
		{"the same report again, from the same home", time.Millisecond, "2001:db8:1:1::6", http.StatusNoContent, 2},
		{"past the home's pace", time.Millisecond, "2001:db8:1:1::7", http.StatusTooManyRequests, 2},
		{"another home on the same site", time.Millisecond, "2001:db8:1:2::5", http.StatusNoContent, 3},
		{"past the site's pace, from a third home", time.Millisecond, "2001:db8:1:3::5", http.StatusTooManyRequests,
			3},
		{"another site", time.Millisecond, "2001:db8:2:1::5", http.StatusNoContent, 4},
		{"the first home, once its pace has refilled", time.Minute, "2001:db8:1:1::7", http.StatusNoContent, 5},
	}
	for _, step := range steps {
		f.clock.Advance(step.advance)
		r := request(http.MethodPut, "/report", raw)
		r.RemoteAddr = netip.AddrPortFrom(netip.MustParseAddr(step.from), 41000).String()
		answer := f.do(r)
		if step.status == http.StatusTooManyRequests {
			wantRefusal(t, answer, http.StatusTooManyRequests, nostr.CodeRateLimited, "")
			if got := answer.Header.Get("Retry-After"); got != "60" {
				t.Errorf("%s: Retry-After %q, want 60, a minute for the pace to refill", step.name, got)
			}
		} else if answer.StatusCode != step.status {
			t.Fatalf("%s: answered %d (%q), want %d", step.name, answer.StatusCode, answer.Header.Get("X-Reason"),
				step.status)
		}
		entries, err := sp.drafts.List()
		if err != nil {
			t.Fatal(err)
		}
		if len(entries) != step.drafts {
			t.Fatalf("%s: %d drafts in the spool, want %d", step.name, len(entries), step.drafts)
		}
	}
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	go sp.site.counts.Run(ctx)
	f.clock.waitFor(t)
	f.clock.Advance(time.Hour)
	f.clock.waitFor(t)
	if lines := f.lines.all(); !slices.ContainsFunc(lines, func(line string) bool {
		return strings.Contains(line, " reported=5 ") && strings.Contains(line, " refused.rate-limited=2 ")
	}) {
		t.Errorf("no hourly line counts 5 reports taken and 2 refused for their pace in %q", lines)
	}
}

// TestReportsArePacedByDefault: a namespace that takes reports and gives no pace keeps the server's, for any app: 20
// reports from a home's network at once, and then one more every 3 minutes; and 200 from a site's network, ten homes'
// worth, and then one more every 18 seconds. A report of blobs the namespace doesn't hold counts as any other.
func TestReportsArePacedByDefault(t *testing.T) {
	raw := reportOf(t, bob, hashOf([]byte("a blob the namespace doesn't hold")))
	reportFrom := func(f *fixture, address string) *http.Response {
		r := request(http.MethodPut, "/report", raw)
		r.RemoteAddr = netip.AddrPortFrom(netip.MustParseAddr(address), 41000).String()
		return f.do(r)
	}
	wantTaken := func(answer *http.Response) {
		t.Helper()
		if answer.StatusCode != http.StatusNotFound {
			t.Fatalf("a report within the pace answered %d (%q), want 404 for a blob it doesn't hold",
				answer.StatusCode, answer.Header.Get("X-Reason"))
		}
	}
	wantPaced := func(answer *http.Response, retry string) {
		t.Helper()
		wantRefusal(t, answer, http.StatusTooManyRequests, nostr.CodeRateLimited, "")
		if got := answer.Header.Get("Retry-After"); got != retry {
			t.Errorf("Retry-After %q, want %s", got, retry)
		}
	}
	t.Run("a home's network", func(t *testing.T) {
		f := newFixture(t, publicImages())
		for range 20 {
			wantTaken(reportFrom(f, "2001:db8:5::1"))
		}
		wantPaced(reportFrom(f, "2001:db8:5::2"), "180")
		f.clock.Advance(3 * time.Minute)
		wantTaken(reportFrom(f, "2001:db8:5::3"))
		wantPaced(reportFrom(f, "2001:db8:5::4"), "180")
	})
	t.Run("a site's network", func(t *testing.T) {
		f := newFixture(t, publicImages())
		for home := range 10 {
			for range 20 {
				wantTaken(reportFrom(f, fmt.Sprintf("2001:db8:5:%x::1", home)))
			}
		}
		wantPaced(reportFrom(f, "2001:db8:5:a::1"), "18")
		f.clock.Advance(18 * time.Second)
		wantTaken(reportFrom(f, "2001:db8:5:a::1"))
	})
}

// TestReadProfileChecksTheReportPace: a profile gives a report pace only where it takes reports, and each network's
// pace is a token bucket, a burst of 1 or more and a time above zero, or nothing, for the server's. Each refusal is at
// its own path.
func TestReadProfileChecksTheReportPace(t *testing.T) {
	const fields = `"v": 1, "rules": {"types": ["application/octet-stream"], "maxBytes": 4096}, "uploaders": "any"`
	tests := []struct {
		name    string
		given   string
		path    string
		problem strict.Problem
	}{
		{"a pace where it takes no reports", `"reportPace": {"net64": {"burst": 5, "every": "1m"}}`, "$.reportPace",
			paceForNoReports},
		{"a burst without its time", `"reports": true, "reportPace": {"net64": {"burst": 5}}`, "$.reportPace.net64",
			badPace},
		{"a time without its burst", `"reports": true, "reportPace": {"net48": {"every": "1m"}}`, "$.reportPace.net48",
			badPace},
		{"a burst below one", `"reports": true, "reportPace": {"net64": {"burst": -1, "every": "1m"}}`,
			"$.reportPace.net64", badPace},
		{"no time to earn one more", `"reports": true, "reportPace": {"net48": {"burst": 5, "every": "0s"}}`,
			"$.reportPace.net48", badPace},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			path := filepath.Join(t.TempDir(), "profile.json")
			writeSeeded(t, "FuzzReadProfile", path, `{`+fields+`, `+tc.given+`}`)
			_, err := readProfile(path)
			var refusals strict.Errors
			if !errors.As(err, &refusals) || len(refusals) != 1 || refusals[0].Path != tc.path ||
				refusals[0].Problem != tc.problem {
				t.Fatalf("readProfile = %v, want %q at %s", err, tc.problem, tc.path)
			}
		})
	}
	path := filepath.Join(t.TempDir(), "profile.json")
	writeSeeded(t, "FuzzReadProfile", path,
		`{`+fields+`, "reports": true, "reportPace": {"net64": {"burst": 5, "every": "1m"}}}`)
	got, err := readProfile(path)
	if err != nil {
		t.Fatalf("readProfile refused a pace for a home's network alone: %v", err)
	}
	if want := (reportPaceProfile{Net64: paceProfile{Burst: 5, Every: config.Duration(time.Minute)}}); got.ReportPace !=
		want {
		t.Errorf("the profile's report pace is %+v, want %+v", got.ReportPace, want)
	}
}

// reportOf is a report by signer of the blob hash names, as spam, as its JSON.
func reportOf(t *testing.T, signer nostrtest.Signer, hash string) []byte {
	t.Helper()
	report, err := signer.Sign(context.Background(), nostr.Event{CreatedAt: start.Unix(), Kind: 1984,
		Tags: [][]string{{"x", hash, "spam"}}, Content: "words the server never keeps"})
	if err != nil {
		t.Fatal(err)
	}
	raw, err := json.Marshal(report)
	if err != nil {
		t.Fatal(err)
	}
	return raw
}
