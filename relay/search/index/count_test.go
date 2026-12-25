package index_test

import (
	"errors"
	"testing"

	"github.com/noidme-git/NamusKit/relay/search/index"
	"github.com/noidme-git/NamusKit/relay/search/query"
)

// A COUNT's filters count together, as NIP-45 counts them: each document once, however many of them find it.
func TestCountCountsWhatSeveralQueriesFindOnceEach(t *testing.T) {
	w := newWorldWith(t, index.Limits{Docs: 100, Tombstones: 100, Postings: 3})
	w.put(listing(1, "cordless drill"))
	w.put(listing(2, "hammer drill"))
	w.put(listing(3, "circular saw"))
	w.put(listing(4, "drill and saw"))
	w.put(listing(5, "work bench"))
	tests := []struct {
		name    string
		queries []query.Query
		docs    int
		scanned int
		err     error
	}{
		{"none", nil, 0, 0, nil},
		{"one", []query.Query{w.query(text("saw"))}, 2, 2, nil},
		{"two that find one listing alike", []query.Query{w.query(text("drill")), w.query(text("saw"))}, 4, 5,
			nil},
		{"the same twice", []query.Query{w.query(text("saw")), w.query(text("saw"))}, 2, 4, nil},
		{"one too costly among them", []query.Query{w.query(text("saw")), w.query(text("sort:new"))}, 0, 0,
			index.ErrTooCostly},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			tally, err := w.index.Count(test.queries...)
			if !errors.Is(err, test.err) {
				t.Fatalf("got %v, want %v", err, test.err)
			}
			if tally.Docs != test.docs || tally.Scanned != test.scanned {
				t.Errorf("Count = %d, scanning %d, want %d, scanning %d", tally.Docs, tally.Scanned, test.docs,
					test.scanned)
			}
		})
	}
}
