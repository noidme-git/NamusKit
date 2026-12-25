package main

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
		"exports.made", "exports.downloaded", "exports.limited", "exports.failed", "exports.broken",
		"alerts.warn", "alerts.page", "alerts.missed", "alerts.unrouted", "alerts.failed",
		"staff.sessions", "staff.orders", "staff.failed",
	}
}
