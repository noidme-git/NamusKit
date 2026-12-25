package main

import (
	"cmp"
	"fmt"
	"net/http"
	"net/netip"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/ratelimit"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// reportPaceProfile is how many reports a namespace takes from each network (BUD-09), counted before a report is read:
// from a home's network and from a site's, as package ratelimit counts networks, so a client that sends one signed
// report again and again, or many, drafts no more tickets than its networks' paces let it. A report needs no login,
// and a draft names no network, so the server is the one part that can pace them. A pace it leaves out is the
// server's (defaultReportPace).
type reportPaceProfile struct {
	// Net64 is each home network's pace: an IPv6 /64, or an IPv4 address.
	Net64 paceProfile `json:"net64"`
	// Net48 is each site's pace: an IPv6 /48, or an IPv4 address.
	Net48 paceProfile `json:"net48"`
}

// paceProfile is a token bucket: Burst at once, and then one more each Every, never more than Burst in hand.
type paceProfile struct {
	// Burst is how many it takes at once.
	Burst int `json:"burst"`
	// Every is how long it takes to earn one more.
	Every config.Duration `json:"every"`
}

// What a profile's report pace is refused with.
const (
	// paceForNoReports is a report pace for a namespace that takes no reports.
	paceForNoReports strict.Problem = `a pace for reports where the namespace takes none: "reportPace" is for "reports"`
	// badPace is a network's pace that isn't a token bucket.
	badPace strict.Problem = "not a pace: a burst of 1 or more and a time above zero, or neither for the server's"
)

// checkReportPace refuses a report pace for a namespace that takes no reports, and a network's pace that isn't a token
// bucket, each refusal at its path.
func (p profile) checkReportPace() error {
	var refusals strict.Collector
	if !p.Reports && p.ReportPace != (reportPaceProfile{}) {
		refusals.Refuse("$.reportPace", paceForNoReports)
	}
	for _, network := range []struct {
		path string
		pace paceProfile
	}{{"$.reportPace.net64", p.ReportPace.Net64}, {"$.reportPace.net48", p.ReportPace.Net48}} {
		if network.pace != (paceProfile{}) && (network.pace.Burst < 1 || network.pace.Every <= 0) {
			refusals.Refuse(network.path, badPace)
		}
	}
	return refusals.Err()
}

// defaultReportPace is the pace of a namespace whose profile gives none, for any app: 20 reports from a home's network
// at once, and then one more every 3 minutes, as a person files no more than some 20 in an hour; and ten homes' worth
// from a site's network, 200 at once, and then one more every 18 seconds.
func defaultReportPace() reportPaceProfile {
	return reportPaceProfile{
		Net64: paceProfile{Burst: 20, Every: config.Duration(3 * time.Minute)},
		Net48: paceProfile{Burst: 200, Every: config.Duration(18 * time.Second)},
	}
}

// reportClass is the class of a report pace's buckets.
const reportClass ratelimit.Class = "blob-reports"

// reportPace paces the reports a namespace takes by the networks they come from: a bucket for each home's network and
// each site's (ratelimit.Networks), under IDs its keyer hashes, so it holds no address in clear. Several goroutines
// may use it at once.
type reportPace struct {
	table *ratelimit.Table
	keyer ratelimit.Keyer
}

// newReportPace makes the pace p gives, with the default's for each network it leaves out, its IDs hashed by keyer,
// on the clock now. It returns ratelimit's refusal of a pace that isn't a token bucket: a burst below 1, or a time
// that isn't above zero.
func newReportPace(p reportPaceProfile, keyer ratelimit.Keyer, now func() time.Time) (*reportPace, error) {
	defaults := defaultReportPace()
	var limits []ratelimit.Limit
	for _, network := range []struct {
		scope ratelimit.Scope
		pace  paceProfile
	}{
		{ratelimit.ScopeNetwork64, cmp.Or(p.Net64, defaults.Net64)},
		{ratelimit.ScopeNetwork48, cmp.Or(p.Net48, defaults.Net48)},
	} {
		limits = append(limits, ratelimit.Limit{Class: reportClass, Scope: network.scope, Burst: network.pace.Burst,
			PerSecond: float64(time.Second) / float64(network.pace.Every)})
	}
	table, err := ratelimit.NewTable(ratelimit.Config{Limits: limits}, now)
	if err != nil {
		return nil, fmt.Errorf("the report pace: %w", err)
	}
	return &reportPace{table: table, keyer: keyer}, nil
}

// take spends one report from the paces of client's networks, and returns false with its refusal when it can't: 429,
// spending nothing, when either has none left, with how long until both have one; or 400 for a client that is no
// address, as when a trusted proxy gives none, whose networks can't be paced.
func (r *reportPace) take(client netip.Addr) (refusal, bool) {
	home, site := ratelimit.Networks(client)
	if !home.IsValid() {
		return invalid("the server can't tell which network the report comes from"), false
	}
	wait, taken := r.table.Take(1, r.keyer.Key(reportClass, ratelimit.ScopeNetwork64, home.String()),
		r.keyer.Key(reportClass, ratelimit.ScopeNetwork48, site.String()))
	if taken {
		return refusal{}, true
	}
	limited := refused(http.StatusTooManyRequests, nostr.CodeRateLimited,
		"this network has sent as many reports as this server takes for now")
	if wait != ratelimit.Never {
		limited.retry = wait
	}
	return limited, false
}
