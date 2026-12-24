// Package follow reads a relay's events, those it holds and those that arrive, for a service beside the relay that
// keeps its own state from them, such as a search index, a sweeper of unused files or a worker that takes reports.
// A follower reads the events one filter matches from a Source, and hands each on to the service:
//
//	follower, err := follow.New(source, filter, follow.Options{})
//	err = follower.Run(ctx, func(e nostr.Event) error { return index.Add(e) })
//
// Run backfills first: it reads the stored events the filter matches, newest first. Then it follows the events that
// arrive, live. It opens the live read before the backfill's first read, and holds what arrives meanwhile, up to a
// count Options bounds, until the backfill ends, so no event falls between the two, and the stored events come
// before the live ones.
//
// handle runs on Run's goroutine, one event at a time.
//
// Level: organism.
package follow
