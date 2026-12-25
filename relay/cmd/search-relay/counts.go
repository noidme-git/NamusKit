package main

import (
	"github.com/noidme-git/NamusKit/relay/search/doc"
	"github.com/noidme-git/NamusKit/relay/search/index"
)

// counterNames names every count the relay keeps, which it writes as one line an hour (package counts), each a word
// no key, address, query or event's text can reach: what it did with the events its relay gave it, by what the index
// did with each listing (put.added and the rest, as index.Outcomes names them), why it made no document of one
// (skipped.kind and skipped.malformed, as doc.Reasons names them), and the listings the ban list kept out
// (events.banned); the requests to delete it applied (deletions); the evictions its moderation ordered (evictions);
// and its reconciles, those that failed, and the listings they forgot (reconciled.forgotten).
func counterNames() []string {
	names := []string{"deletions", "events.banned", "evictions", "reconciles", "reconciles.failed",
		"reconciled.forgotten"}
	for _, outcome := range index.Outcomes() {
		names = append(names, "put."+string(outcome))
	}
	for _, reason := range doc.Reasons() {
		names = append(names, "skipped."+string(reason))
	}
	return names
}
