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
	ranker     rank.Ranker
	limits     Limits
	now        func() time.Time
	lock       sync.Mutex
	next       int                      // the slot of the next document taken
	held       map[nostr.Address]*entry // the document held at each address
	byID       map[string]*entry        // the documents held, by their events' IDs
	tombstones tombstones               // what it remembers of documents it doesn't hold, up to its limit
	evicted    evictions                // what evictions named, kept out for good
	all        postings                 // every document held
	words      map[string]postings      // the documents whose fields hold each word key, in any field
	lengths    map[doc.Field]int        // how many words each field holds, over every document held
	topics     map[string]postings      // the documents with each topic (t): a category, or one of its ancestors
	cells      map[string]postings      // the documents with each cell (g), at every length they give
	labels     map[label]postings       // the documents with each label in the namespace (l)
	prices     []*entry                 // the documents with a price, as byPrice orders them
	expiries   expiries                 // the documents that expire, the first to expire on top
}

// entry is one document the index holds.
type entry struct {
	slot     int // when the index took it, counted from 0: the order every list of documents keeps
	doc      doc.Doc
	price    float64 // its price's amount, as a number, when priced
	priced   bool    // whether it has a price
	expiring int     // its place among the expiries, or notExpiring
}

// New makes an empty index that orders what it finds with ranker, made by rank.New, holds no more than limits allow,
// and takes the time from now. It refuses no clock with ErrClock, and limits it can't keep with ErrLimits.
func New(ranker rank.Ranker, limits Limits, now func() time.Time) (*Index, error) {
	if now == nil {
		return nil, ErrClock
	}
	if !limits.keepable() {
		return nil, ErrLimits
	}
	return &Index{
		ranker:     ranker,
		limits:     limits,
		now:        now,
		held:       map[nostr.Address]*entry{},
		byID:       map[string]*entry{},
		tombstones: newTombstones(limits.Tombstones),
		evicted:    newEvictions(),
		words:      map[string]postings{},
		lengths:    map[doc.Field]int{},
		topics:     map[string]postings{},
		cells:      map[string]postings{},
		labels:     map[label]postings{},
	}, nil
}

// Outcome is what Put did with a document: a word a program counts them under, such as "added".
type Outcome string

// The outcomes of Put.
const (
	// Added is a document the index holds now, at an address that held none.
	Added Outcome = "added"
	// Replaced is a document the index holds now in place of an older version at its address.
	Replaced Outcome = "replaced"
	// Unchanged is a version the index has seen at its address already, or one no newer than a version it has seen
	// there or than the end a deletion made of the address's versions, which changes nothing.
	Unchanged Outcome = "unchanged"
	// Evicted is a document an eviction named, which the index doesn't take.
	Evicted Outcome = "evicted"
	// Deleted is a document whose author asked to delete its event (NIP-09) before it came, which the index doesn't
	// take.
	Deleted Outcome = "deleted"
	// Expired is a document that has expired (NIP-40), which the index doesn't take.
	Expired Outcome = "expired"
	// Full is a document at an address that holds none, which the index doesn't take while it holds as many
	// documents as its limits allow. It leaves no trace: given again once there's room, the document is taken.
	Full Outcome = "full"
)

// Outcomes lists every Outcome, so a program can name a counter for each before it counts.
func Outcomes() []Outcome {
	return []Outcome{Added, Replaced, Unchanged, Evicted, Deleted, Expired, Full}
}

// Put takes d, a document doc.Builder made, and says what it did with it. The newest version at an address wins, as
// NIP-01 orders them: a document made later than the version held there, or in the same second with the lower ID,
// replaces it, and any other changes nothing, the version held itself again among them. A newer version ends the one
// held even when the index doesn't take it, as when an eviction named it, its author deleted it or it has expired.
// A document it would take at an address that holds none is refused as Full while the index holds Limits.Docs
// documents, and changes nothing.
func (x *Index) Put(d doc.Doc) Outcome {
	x.lock.Lock()
	defer x.lock.Unlock()
	now := x.now()
	x.sweep(now)
	if seen, isSeen := x.seen(d.Address); isSeen && !versionOf(d).replaces(seen) {
		return Unchanged
	}
	older := x.held[d.Address]
	refusal := x.refusal(d, now)
	if refusal == "" && older == nil && len(x.held) >= x.limits.Docs {
		return Full
	}
	if older != nil {
		x.drop(older)
	}
	if refusal != "" {
		x.tombstones.keepVersion(d.Address, versionOf(d))
		return refusal
	}
	x.hold(d)
	if older != nil {
		return Replaced
	}
	return Added
}

// refusal is why the index doesn't take d at now, whatever room it has: an eviction named it (Evicted), its author
// deleted it (Deleted) or it has expired (Expired); empty when nothing keeps it out.
func (x *Index) refusal(d doc.Doc, now time.Time) Outcome {
	switch {
	case x.evicted.name(d):
		return Evicted
	case x.isDeleted(d):
		return Deleted
	case expired(d, now):
		return Expired
	}
	return ""
}

// Search gives the scores of the documents q finds, in q's order, the first first, and no more than its filter's
// limit: each names its document by ID, and gives its place in the order, as a cursor after it marks it.
func (x *Index) Search(q query.Query) []rank.Score {
	x.lock.Lock()
	defer x.lock.Unlock()
	now := x.now()
	x.sweep(now)
	request := rank.Request{Words: lookups(q), Order: rank.Order(q.Sort), Centre: q.Near}
	stats := x.stats(request.Words)
	found := x.find(q)
	scores := make([]rank.Score, 0, len(found))
	for _, e := range found {
		scores = append(scores, x.ranker.Score(e.doc, request, stats, now))
	}
	slices.SortFunc(scores, rank.Compare)
	if limit := q.Filter.Limit; limit != nil && *limit < int64(len(scores)) {
		scores = scores[:max(*limit, 0)]
	}
	return scores
}

// Count gives how many documents q finds, whatever its filter's limit.
func (x *Index) Count(q query.Query) int {
	x.lock.Lock()
	defer x.lock.Unlock()
	x.sweep(x.now())
	return len(x.find(q))
}

// hold takes d into every list it belongs in, after every document held before it; its address's tombstone, if it
// has one, goes, as d carries the address's version now.
func (x *Index) hold(d doc.Doc) {
	e := &entry{slot: x.next, doc: d, expiring: notExpiring}
	e.price, e.priced = amount(d.Price)
	x.next++
	x.held[d.Address] = e
	x.byID[d.ID] = e
	x.tombstones.clear(d.Address)
	x.all = x.all.with(e)
	for _, key := range keysOf(d) {
		x.words[key] = x.words[key].with(e)
	}
	for field, words := range d.Words {
		x.lengths[field] += len(words)
	}
	for _, topic := range distinct(d.Topics) {
		x.topics[topic] = x.topics[topic].with(e)
	}
	for _, cell := range distinct(d.Cells) {
		x.cells[cell] = x.cells[cell].with(e)
	}
	for _, text := range distinct(d.Labels) {
		x.labels[labelOf(text)] = x.labels[labelOf(text)].with(e)
	}
	if e.priced {
		at, _ := slices.BinarySearchFunc(x.prices, e, byPrice)
		x.prices = slices.Insert(x.prices, at, e)
	}
	x.expire(e)
}

// leave drops e, and keeps its version as its address's tombstone, so no older version comes back.
func (x *Index) leave(e *entry) {
	x.drop(e)
	x.tombstones.keepVersion(e.doc.Address, versionOf(e.doc))
}

// seen gives the newest version the index knows at address: the document's it holds there, or the one the
// address's tombstone keeps.
func (x *Index) seen(address nostr.Address) (version, bool) {
	if e := x.held[address]; e != nil {
		return versionOf(e.doc), true
	}
	return x.tombstones.version(address)
}

// drop takes e out of every list hold put it in.
func (x *Index) drop(e *entry) {
	d := e.doc
	delete(x.held, d.Address)
	delete(x.byID, d.ID)
	x.all = x.all.without(e)
	for _, key := range keysOf(d) {
		takeOut(x.words, key, e)
	}
	for field, words := range d.Words {
		if x.lengths[field] -= len(words); x.lengths[field] == 0 {
			delete(x.lengths, field)
		}
	}
	for _, topic := range distinct(d.Topics) {
		takeOut(x.topics, topic, e)
	}
	for _, cell := range distinct(d.Cells) {
		takeOut(x.cells, cell, e)
	}
	for _, text := range distinct(d.Labels) {
		takeOut(x.labels, labelOf(text), e)
	}
	if e.priced {
		if at, found := slices.BinarySearchFunc(x.prices, e, byPrice); found {
			x.prices = slices.Delete(x.prices, at, at+1)
		}
	}
	x.unexpire(e)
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
