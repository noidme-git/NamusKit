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
	slices.SortFunc(scores, rank.Compare)
	if limit := q.Filter.Limit; limit != nil && *limit < int64(len(scores)) {
		scores = scores[:max(*limit, 0)]
	}
	return Page{Scores: scores, Scanned: scanned}, nil
}

// Count gives how many documents q finds, whatever its filter's limit, and how many postings it scanned. It refuses
// a query as Search does.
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
