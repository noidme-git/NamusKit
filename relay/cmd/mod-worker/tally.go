package main

import "github.com/noidme-git/NamusKit/relay/counts"

// newCounts makes the worker's counts, on clock, under the names countNames gives, which write a line an hour to log:
// the only line the worker writes while nothing fails.
func newCounts(clock counts.Clock, log func(line string)) (*counts.Counts, error) {
	return counts.New("mod-worker", countNames(), clock, log)
}

// tally is where the worker counts what it does, each under one of the names countNames gives.
type tally interface {
	// Add adds n to the counter of that name.
	Add(name string, n int)
}

// countNames are the names of the worker's counters, in the order its counts' line gives them.
func countNames() []string {
	return []string{
		"reports.opened", "reports.joined", "reports.repeated", "reports.refused", "reports.later",
		"drafts.opened", "drafts.joined", "drafts.refused", "drafts.damaged",
		"updates.sent", "updates.failed.unsent", "holds.run", "wraps.deleted", "steps.stuck", "steps.failed",
		"evidence.sealed", "labels.published", "labels.withdrawn", "notices.sent",
		"vanishes.carried", "vanishes.refused", "vanishes.stuck",
		"exports.made", "exports.downloaded", "exports.limited", "exports.failed", "exports.broken",
		"alerts.warn", "alerts.page", "alerts.missed", "alerts.unrouted", "alerts.failed",
		"staff.sessions", "staff.orders", "staff.failed",
	}
}
