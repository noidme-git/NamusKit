package main

import (
	"github.com/noidme-git/NamusKit/relay/search/doc"
	"github.com/noidme-git/NamusKit/relay/search/index"
)

// What the relay counts of what it serves, beside its refusals (refusedCount) and what its mirror does.
const (
	// countConnections counts the connections the relay takes.
	countConnections = "connections"
	// countRequests counts the REQs answered with what their searches found, and an EOSE.
	countRequests = "requests"
	// countCounted counts the COUNTs answered with a count.
	countCounted = "counted"
	// countReplyFaults counts the replies the relay couldn't write, each a fault in the relay itself that closes its
	// connection.
	countReplyFaults = "replies.failed"
	// countHTTPErrors counts the lines the HTTP server's own error log would write, which name clients' addresses.
	countHTTPErrors = "http.errors"
)

// refusedCount is the count of the refusals of rule: the relay's own (refusal) or its budget's (budget.Refusal), by
// its id after "refused.", such as refused.search.cost.
func refusedCount(rule string) string {
	return "refused." + rule
}

// counterNames names every count the relay keeps, which it writes as one line an hour (package counts), each a word
// no key, address, query or event's text can reach. Of what it serves: the connections it took, the REQs and COUNTs
// it answered (requests and counted), each refusal by its rule, its own and its budget's (refusedCount), the replies
// it couldn't write, and the HTTP server's errors. Of what its relay gave it: what the index did with each listing
// (put.added and the rest, as index.Outcomes names them), why it made no document of one (skipped.kind and
// skipped.malformed, as doc.Reasons names them), and the listings the ban list kept out (events.banned); the requests
// to delete it applied (deletions); the evictions its moderation ordered (evictions); and its reconciles, those that
// failed, and the listings they forgot (reconciled.forgotten).
func counterNames() []string {
	names := []string{countConnections, countRequests, countCounted, countReplyFaults, countHTTPErrors}
	for _, r := range everyRefusal() {
		names = append(names, refusedCount(string(r)))
	}
	for _, r := range budgetRefusals() {
		names = append(names, refusedCount(string(r)))
	}
	names = append(names, "deletions", "events.banned", "evictions", "reconciles", "reconciles.failed",
		"reconciled.forgotten")
	for _, outcome := range index.Outcomes() {
		names = append(names, "put."+string(outcome))
	}
	for _, reason := range doc.Reasons() {
		names = append(names, "skipped."+string(reason))
	}
	return names
}
