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
}

// Tally is how many documents a query finds, as Count gives it.
type Tally struct {
	// Docs is how many documents the query finds, whatever its filter's limit.
	Docs int
	// Scanned is how many postings finding them scanned, as for a Page.
	Scanned int
}

// Search gives a page of what q finds: the scores of the documents, in q's order, the first first, no more than its
// filter's limit, and how many postings it scanned. It refuses with ErrTooCostly, before it scans any, a query whose
// narrowest lists hold more postings than Limits.Postings.
//
// When q has a cursor (after:), the page starts just past the place it marks in q's order: the page before gave it
// as Page.Next. A forged cursor marks a place too, so it only moves where the page starts, and finds nothing q
// wouldn't. Pages by cursor never repeat or skip a document while the index holds the same documents, whenever each
// is asked, as a document's place in an order doesn't move as time passes. A document put or dropped between pages
// comes or goes; in relevance order, where BM25 weighs a word by how many documents hold it, that may move others a
// little across the cursor, and in the other orders it moves none.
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
		score := x.ranker.Score(e.doc, request, stats, now)
		if q.After == nil || rank.Compare(score, placeOf(*q.After)) > 0 {
			scores = append(scores, score)
		}
	}
	slices.SortFunc(scores, rank.Compare)
	page := Page{Scores: scores, Scanned: scanned}
	if limit := q.Filter.Limit; limit != nil && *limit < int64(len(scores)) {
		page.Scores = scores[:max(*limit, 0)]
		if last := len(page.Scores) - 1; last >= 0 {
			page.Next = cursorAt(page.Scores[last])
		}
	}
	return page, nil
}

// Count gives how many documents q finds, whatever its filter's limit and its cursor, which marks a place to page
// from and asks for no fewer documents, and how many postings it scanned. It refuses a query as Search does.
func (x *Index) Count(q query.Query) (Tally, error) {
	x.lock.Lock()
	defer x.lock.Unlock()
	x.sweep(x.now())
	found, scanned, err := x.find(q)
	if err != nil {
		return Tally{}, err
	}
	return Tally{Docs: len(found), Scanned: scanned}, nil
}

// placeOf is the place in an order that cursor marks, as a score rank.Compare orders: its value in the order, its
// published date and its ID. cursorAt writes a cursor for a place, so the index alone says what a cursor means.
func placeOf(cursor query.Cursor) rank.Score {
	return rank.Score{Value: cursor.Score, Published: cursor.Published, ID: cursor.ID}
}

// cursorAt is the cursor that marks score's place, so the page after it starts just past score's document.
func cursorAt(score rank.Score) *query.Cursor {
	return &query.Cursor{Score: score.Value, Published: score.Published, ID: score.ID}
}
