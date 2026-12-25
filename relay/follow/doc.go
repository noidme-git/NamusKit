// Package follow reads a relay's events, those it holds and those that arrive, for a service beside the relay that
// keeps its own state from them, such as a search index, a sweeper of unused files or a worker that takes reports.
// A follower reads the events one filter matches from a Source, and hands each on to the service:
//
//	points, err := journal.Open[follow.ResumePoint](journal.Options{Dir: stateDir, Name: "follow"})
//	follower, err := follow.New(source, filter, follow.Options{Resume: points})
//	err = follower.Run(ctx, func(e nostr.Event) error { return index.Add(e) })
//
// Run backfills first: it reads the stored events the filter matches, newest first, by pages. Each page asks for the
// events made at or before the oldest second of the page before it (an until), so the events of a second a page's
// edge cuts through come again in the next page rather than being missed. A second that fills a whole page it reads
// again whole, with no limit, which a source with no cap of its own, such as a ScanSource, gives in full. Then it
// follows the events that arrive, live. It opens the live read before the backfill's first page, and holds what
// arrives meanwhile, up to a count, until the backfill ends, so no event falls between the two, and the stored events
// come before the live ones.
//
// An event's created_at isn't the order events arrive in: NIP-59 backdates gift wraps by up to two days, and an author
// dates an event as they like within the relay's date window. So a follower keeps a resume point in a journal (package
// journal): the latest created_at of the events it handed on, never later than its own clock showed when the event
// arrived, so an event dated ahead can't move the point past events not yet read. A follower made again from its
// journal, as after a restart, a later Run of the same follower, journal or not, and one that reads again after a
// failure read from the resume point less a margin, which must be at least how far behind its arrival the relay lets an
// event's created_at be: two days by default, for gift wraps. It saves the point when a backfill ends, at most once a
// minute while live, and as Run returns, and ignores a point saved for another filter. So a pass that must see every
// stored event, such as one that builds its state again, makes a new follower with no journal.
//
// It drops an event it handed on already while it remembers the event's ID, among a bounded count of the last IDs,
// and an event the read's filter doesn't match. It doesn't verify events: a Source gives them as its relay verified
// them. Delivery is at least once: after a restart, a read again or a forgotten ID, an event can come again, so
// handle must take an event twice without harm. handle runs on Run's goroutine, one event at a time, and the
// follower records an event as handed on, and moves its resume point past it, only once handle returns without an
// error.
//
// A follower sees an event leave the relay only when a message says so: one deleted on the relay's own machine, or
// one that expired, is simply no longer there. So a service that keeps state from the events it was handed takes the
// deletes it's told of as they come, and now and then calls Reconcile with the IDs it holds, which reports those the
// relay no longer holds.
//
// When the source fails, or more events arrive than its queue holds, while it backfills or while handle is slower
// than they arrive, the follower waits and reads again from its resume point; one that reads live only has none, and
// misses what arrives meanwhile. The waits grow from a second to a minute, partly random so followers that failed
// together don't all try again together, on the clock and the randomness Options give; they start again from a second
// once the follower has been live for a minute. Its states are Backfilling, Live and Reconnecting, and Stopped while
// Run doesn't run.
//
// A SocketSource reads a relay over a WebSocket with NIP-01's REQ and CLOSE, each read a connection of its own:
// a service beside the relay reads the relay's own port on loopback, without the gate in front of it. A ScanSource
// runs a command that prints stored events as JSON lines, such as the relay's own scan of its database, never
// through a shell; it reads no live event, so a follower takes it as Options.Stored, for its backfill, beside a
// SocketSource for what arrives. Both are RawSources, which give each event's JSON as their relay sent it too, and
// RunRaw hands it on beside the event, for a service that serves the events again as they are, such as a search
// relay.
//
// Every bound is a count: the events a page asks for, which it takes whole before it hands any on, so handle's time
// never holds a read open; the arriving events held until it hands them on; the IDs it remembers; and the IDs each of
// Reconcile's reads asks for. A ScanSource's lines are held to a length too. A second read whole, with no limit, holds
// no more, as it hands its events on as they come. It logs what goes wrong through Options.Log, and what it works
// around, never an event or its ID; a follower whose work goes right writes no line, as it tells its states to
// Options.OnState and its events to handle, which a program counts as it chooses.
//
// Level: organism.
package follow
