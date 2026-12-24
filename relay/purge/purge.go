// Package purge holds the adapters a server drops the copies a cache keeps of its URLs with (contract.CachePurger),
// as when a blob it served is deleted or quarantined. NoCache, the default, is the purger of a server no cache stands
// in front of. An adapter for a cache's own purging service takes its place where one does.
//
// Level: organism.
package purge

import "context"

// NoCache is the purger of a server that no cache stands in front of: no copy of its URLs is kept anywhere but the
// server, so there is nothing to drop. Its zero value is ready to use.
type NoCache struct{}

// Purge drops nothing and returns nil at once, however ctx stands, so a caller that purges until a purge succeeds
// never tries again.
func (NoCache) Purge(context.Context, []string) error {
	return nil
}
