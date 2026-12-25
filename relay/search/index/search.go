package index

import (
	"slices"

	"github.com/noidme-git/NamusKit/relay/search/query"
	"github.com/noidme-git/NamusKit/relay/search/rank"
)

// Page is a page of what a query finds, as Search gives it.
type Page struct {
	// Scores are the scores of the documents found, in the query's order, the first first: each names its document by
	// ID, and gives its place in the order.
	Scores []rank.Score
	// Next is where the page ended, when more follow it: the cursor a client asks for the next page after, as after:
	// gives it (Next.Encode writes its text), which marks the place of the page's last document in the query's order.
	// It's nil on the page that holds the last of what the query finds, and on one that holds none.
	Next *query.Cursor
	// Scanned is how many postings finding them scanned: those of the lists the index took its candidates from, the
	// narrowest of the query's, which is what one query costs it.
	Scanned int
	// Events are the events of the documents found, one for each score, in the same order: each document's Event,
	// the bytes its event was stored as (doc.Builder.Stored), or nil for a document made with none. They're the
	// documents' own bytes, not copies: a caller sends them as they are, and changes none.
	Events [][]byte
}

// Tally is how many documents a query finds, as Count gives it.
type Tally struct {
	// Docs is how many documents the query finds, whatever its filter's limit.
	Docs int
	// Scanned is how many postings finding them scanned, as for a Page.
	Scanned int
}

// Search gives a page of what q finds: the scores of the documents, in q's order, the first first, no more than its
// filter's limit, their stored events, and how many postings it scanned. It refuses with ErrTooCostly, before it
// scans any, a query whose narrowest lists hold more postings than Limits.Postings.
//
// When q has a cursor (after:), the page starts just past the place it marks in q's order: the page before gave it
// as Page.Next. A cursor marks the place of the document it was made at, as that document scores now, while q still
// finds it, and else the place it gives. A forged cursor marks a place too, so it only moves where the page starts,
// and finds nothing q wouldn't.
//
// Pages by cursor never repeat or skip a document while the index holds the same documents, whenever each is asked,
// as a document's place in an order doesn't move as time passes. A document put or dropped between pages comes or
// goes, and in the orders but relevance it moves no other. In relevance order, where BM25 weighs each word by how
// many documents hold it and each field by its average length, it moves every value, and the cursor's place moves
// with its document's, so it moves another document across the cursor only when it changes that document's order
// against the cursor's own, or when the cursor's own document is the one gone, as its value from before then marks
// the place.
func (x *Index) Search(q query.Query) (Page, error) {
	x.lock.Lock()
	defer x.lock.Unlock()
	now := x.now()
	x.sweep(now)
	found, scanned, err := x.find(q)
	if err != nil {
		return Page{}, err
	}
	request := rank.Request{Words: lookups(q), Order: rank.Order(q.Sort), Centre: q.Near}
	stats := x.stats(request.Words)
	scores := make([]rank.Score, 0, len(found))
	for _, e := range found {
		scores = append(scores, x.ranker.Score(e.doc, request, stats, now))
	}
	if q.After != nil {
		place := placeOf(*q.After, scores)
		scores = slices.DeleteFunc(scores, func(s rank.Score) bool { return rank.Compare(s, place) <= 0 })
	}
	slices.SortFunc(scores, rank.Compare)
	page := Page{Scores: scores, Scanned: scanned}
	if limit := q.Filter.Limit; limit != nil && *limit < int64(len(scores)) {
		page.Scores = scores[:max(*limit, 0)]
		if last := len(page.Scores) - 1; last >= 0 {
			page.Next = cursorAt(page.Scores[last])
		}
	}
	page.Events = make([][]byte, len(page.Scores))
	for at, score := range page.Scores {
		page.Events[at] = x.byID[score.ID].doc.Event
	}
	return page, nil
}

// Count gives how many documents the queries find together, each once however many of them find it, as NIP-45
// counts a request's filters, whatever their filters' limits and their cursors, which mark a place to page from and
// ask for no fewer documents; and how many postings it scanned for them all. With no query, it counts none. It
// refuses each query as Search does, and gives no count when it refuses one.
func (x *Index) Count(queries ...query.Query) (Tally, error) {
	x.lock.Lock()
	defer x.lock.Unlock()
	x.sweep(x.now())
	var tally Tally
	var together map[*entry]bool // the documents found, when more than one query finds them
	for _, q := range queries {
		found, scanned, err := x.find(q)
		if err != nil {
			return Tally{}, err
		}
		tally.Scanned += scanned
		if len(queries) == 1 {
			tally.Docs = len(found)
			break
		}
		if together == nil {
			together = make(map[*entry]bool, len(found))
		}
		for _, e := range found {
			together[e] = true
		}
	}
	if len(queries) > 1 {
		tally.Docs = len(together)
	}
	return tally, nil
}

// placeOf is the place in an order that cursor marks, as a score rank.Compare orders, among scores, those of the
// documents a query finds now: the score of the document it names by its ID and published date, as a cursor made at
// a document names it, while the query still finds that document, so its place moves with the document's when what
// the index holds changes every value in relevance order; and else the place it gives, its value, published date and
// ID. cursorAt writes a cursor for a place, so the index alone says what a cursor means.
func placeOf(cursor query.Cursor, scores []rank.Score) rank.Score {
	named := slices.IndexFunc(scores, func(s rank.Score) bool {
		return s.ID == cursor.ID && s.Published == cursor.Published
	})
	if named >= 0 {
		return scores[named]
	}
	return rank.Score{Value: cursor.Score, Published: cursor.Published, ID: cursor.ID}
}

// cursorAt is the cursor that marks score's place, so the page after it starts just past score's document.
func cursorAt(score rank.Score) *query.Cursor {
	return &query.Cursor{Score: score.Value, Published: score.Published, ID: score.ID}
}
