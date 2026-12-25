package index

import (
	"slices"
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/search/doc"
	"github.com/noidme-git/NamusKit/relay/search/query"
	"github.com/noidme-git/NamusKit/relay/search/rank"
)

// Index holds a search relay's documents and finds those a query asks for. Make one with New.
type Index struct {
	ranker  rank.Ranker
	now     func() time.Time
	lock    sync.Mutex
	next    int                      // the slot of the next document taken
	held    map[nostr.Address]*entry // the document held at each address
	all     postings                 // every document held
	words   map[string]postings      // the documents whose fields hold each word key, in any field
	lengths map[doc.Field]int        // how many words each field holds, over every document held
}

// entry is one document the index holds.
type entry struct {
	slot int // when the index took it, counted from 0: the order every list of documents keeps
	doc  doc.Doc
}

// New makes an empty index that orders what it finds with ranker, made by rank.New, and takes the time from now. It
// refuses no clock with ErrClock.
func New(ranker rank.Ranker, now func() time.Time) (*Index, error) {
	if now == nil {
		return nil, ErrClock
	}
	return &Index{
		ranker:  ranker,
		now:     now,
		held:    map[nostr.Address]*entry{},
		words:   map[string]postings{},
		lengths: map[doc.Field]int{},
	}, nil
}

// Outcome is what Put did with a document: a word a program counts them under, such as "added".
type Outcome string

// The outcomes of Put.
const (
	// Added is a document the index holds now, at an address that held none.
	Added Outcome = "added"
)

// Outcomes lists every Outcome, so a program can name a counter for each before it counts.
func Outcomes() []Outcome {
	return []Outcome{Added}
}

// Put takes d, a document doc.Builder made, and says what it did with it.
func (x *Index) Put(d doc.Doc) Outcome {
	x.lock.Lock()
	defer x.lock.Unlock()
	x.hold(d)
	return Added
}

// Search gives the scores of the documents q finds, in q's order, the first first: each names its document by ID,
// and gives its place in the order, as a cursor after it marks it.
func (x *Index) Search(q query.Query) []rank.Score {
	x.lock.Lock()
	defer x.lock.Unlock()
	now := x.now()
	request := rank.Request{Words: lookups(q), Order: rank.Order(q.Sort), Centre: q.Near}
	stats := x.stats(request.Words)
	found := x.find(q)
	scores := make([]rank.Score, 0, len(found))
	for _, e := range found {
		scores = append(scores, x.ranker.Score(e.doc, request, stats, now))
	}
	slices.SortFunc(scores, rank.Compare)
	return scores
}

// Count gives how many documents q finds.
func (x *Index) Count(q query.Query) int {
	x.lock.Lock()
	defer x.lock.Unlock()
	return len(x.find(q))
}

// hold takes d into every list it belongs in, after every document held before it.
func (x *Index) hold(d doc.Doc) {
	e := &entry{slot: x.next, doc: d}
	x.next++
	x.held[d.Address] = e
	x.all = x.all.with(e)
	for _, key := range keysOf(d) {
		x.words[key] = x.words[key].with(e)
	}
	for field, words := range d.Words {
		x.lengths[field] += len(words)
	}
}

// find gives the documents that meet every condition of q, in the order the index took them.
func (x *Index) find(q query.Query) []*entry {
	words := lookups(q)
	var found []*entry
	for _, e := range x.narrowest(words) {
		if x.matches(e, q, words) {
			found = append(found, e)
		}
	}
	return found
}

// narrowest gives the shortest list that holds every document q can find: the postings of the word key fewest
// documents hold, or every document held when q looks up no word.
func (x *Index) narrowest(words []string) postings {
	if len(words) == 0 {
		return x.all
	}
	shortest := x.words[words[0]]
	for _, word := range words[1:] {
		if list := x.words[word]; len(list) < len(shortest) {
			shortest = list
		}
	}
	return shortest
}

// matches reports whether e meets every condition of q: its fields hold each of words, q's lookups, and each of q's
// phrases in a row in one field.
func (x *Index) matches(e *entry, q query.Query, words []string) bool {
	for _, word := range words {
		if !x.words[word].holds(e) {
			return false
		}
	}
	for _, phrase := range q.Phrases {
		if !hasPhrase(e.doc, phrase) {
			return false
		}
	}
	return true
}

// stats are what a ranking knows of the documents held, for the word keys words.
func (x *Index) stats(words []string) rank.Stats {
	stats := rank.Stats{Docs: len(x.all), Frequencies: make(map[string]int, len(words)),
		Lengths: make(map[doc.Field]float64, len(x.lengths))}
	for _, word := range words {
		stats.Frequencies[word] = len(x.words[word])
	}
	if len(x.all) > 0 {
		for field, total := range x.lengths {
			stats.Lengths[field] = float64(total) / float64(len(x.all))
		}
	}
	return stats
}

// lookups gives the word keys q looks up: its words, then its phrases' words, each once.
func lookups(q query.Query) []string {
	words := slices.Clone(q.Words)
	for _, phrase := range q.Phrases {
		for _, word := range phrase {
			if !slices.Contains(words, word) {
				words = append(words, word)
			}
		}
	}
	return words
}

// keysOf gives the word keys d's fields hold, each once.
func keysOf(d doc.Doc) []string {
	var keys []string
	seen := map[string]bool{}
	for _, field := range doc.Fields() {
		for _, word := range d.Words[field] {
			if !seen[word] {
				seen[word] = true
				keys = append(keys, word)
			}
		}
	}
	return keys
}

// hasPhrase reports whether one of d's fields holds phrase's keys in a row.
func hasPhrase(d doc.Doc, phrase []string) bool {
	for _, words := range d.Words {
		for at := 0; at+len(phrase) <= len(words); at++ {
			if slices.Equal(words[at:at+len(phrase)], phrase) {
				return true
			}
		}
	}
	return false
}
