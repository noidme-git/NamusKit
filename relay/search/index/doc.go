// Package index holds a search relay's documents in memory and answers its queries (S-7). A search relay puts in the
// document (package doc) of each listing it follows, and asks the queries (package query) its clients send; an Index
// finds the documents that meet a query and gives them in the query's order (package rank), and Count says how many
// there are, as NIP-45's COUNT asks.
//
// It keeps an inverted index of word keys: for each key, the documents whose fields hold it, in the order they were
// put in. A query finds a document whose fields hold every one of its words, each in any field, and each of its
// phrases' words in a row within one field. The keys are those one key function, such as relay/fold's, gave the
// documents' words and the queries', so the index never reads text: a search relay gives doc.NewBuilder and
// query.NewParser the same key function, and the index finds a query's keys among its documents'.
//
// Beside the words, it keeps the documents with each topic (a listing's category and every ancestor of it), each
// cell (its place, at every length it gives) and each label in the namespace (its attributes), and those with a price
// in price order. A query's words, its filter's tag conditions, its area, the values its specs name and its price
// range each give lists of documents, and the index reads those with the fewest postings, a posting being one
// document in one list, and checks each document against every condition: the filter's, as nostr.Filter.Matches
// checks an event's, on the tags a document keeps (t, g and l), so no document meets a condition on another tag; one
// of the area's cells; a price in the range, both ends included; and a label giving each spec's value, or a whole
// number in its range. Search gives no more than the filter's limit, from just past the place a query's cursor marks
// (after:) in its order, and the cursor where its page ended (Page.Next), with the bytes each document's event was
// stored as (Page.Events), which a search relay sends as they are; Stored gives those of every document held, which
// a program rebuilds an index from. Pages by cursor never repeat or skip a
// document while the documents held stay the same; and as a cursor marks its document's place as the document scores
// now, a document put or dropped between pages moves another across the cursor only in relevance order, when it
// changes the two documents' order, or when the cursor's own document went, as Search details. Count counts
// every document found, whatever the limit and the cursor, and those several queries find together once each, as
// NIP-45 counts a request's filters. A document its builder hides, such as a sold listing,
// stays held, and a query finds it only when it includes its status (include:sold).
//
// The postings it reads are what a query costs, a count, never a time: Search and Count give how many they scanned,
// and refuse a query whose lists hold more than Limits.Postings with ErrTooCostly, before they read any. A query with
// nothing to narrow by reads every document held. It reads a filter's lists once, so checking a document costs no
// more than the document's own values, however long the lists.
//
// It holds one document at each address, its newest version, as NIP-01 orders them (nostr.Event.Replaces): made
// later, or in the same second with the lower ID. It remembers the newest version it has seen at each address after
// that version goes, as a tombstone, so an older one that arrives late, as a follower's backfill gives them newest
// first, doesn't come back.
//
// Delete applies a request to delete events (NIP-09, kind 5) to its author's own documents only: an event named by
// its ID goes, and an address's versions made up to the request's created_at go; another key's request for them
// changes nothing, so no key hides another's listing. What a request named stays out when it comes later, as a
// follower's backfill gives a deletion before the listing it deletes: the request is a tombstone too.
//
// Forget drops the documents of events their relay no longer holds, deleted on the relay's own machine or pruned,
// which no event tells a follower of: a program checks the IDs that IDs gives against its relay (package follow's
// Reconcile) and forgets those gone. It keeps no tombstone, as the index mirrors its relay: an event the relay takes
// again, as an import brings one back, is taken again.
//
// Evict drops what a relay's moderation names, whoever made it, as a takedown asks: events by ID, every version at an
// address, every event by a key. What an eviction named stays out for good, at any version and made at any time, for
// as long as the index lives. An eviction has no date and no end, so it isn't a request to vanish (NIP-62), which
// ends only the events its key made before it; and what a ban that lapses or is lifted lets back in, or an event held
// for review that a moderator lets through, the index takes only once it's rebuilt, as a program that starts again
// rebuilds it from its relay. Evictions gives what they named, which a program gives the new index it rebuilds this
// one into for other settings, so what they named stays out across that rebuild.
//
// A document that gives an expiration (NIP-40) goes at it, on the clock the index is made with: the documents that
// expire sit in a min-heap, the first to expire on top, and each call first drops those whose time has come, at it
// or after. Put doesn't take a document that has expired already.
//
// It holds no more than its Limits allow, so it stays within the memory its operator gives it, but for what evictions
// name, which no limit bounds, as only the relay's moderation names it. Put refuses a document at an address that
// holds none while it holds Limits.Docs (Full), and a search relay that rebuilds the index at start refuses to start
// when a rebuild meets that limit. Past Limits.Tombstones, it forgets the oldest tombstone first, and what a forgotten
// one kept out is taken if it's given again; what evictions name is no tombstone.
//
// It works in memory, with no I/O and no logging, and takes the time from the clock it's made with. Goroutines may
// share an Index: each call holds it alone while it runs.
//
// Level: molecule.
package index
