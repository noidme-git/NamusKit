package rank_test

import (
	"maps"
	"math/rand/v2"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/geohash"
	"github.com/noidme-git/NamusKit/relay/nip99"
	"github.com/noidme-git/NamusKit/relay/search/doc"
	"github.com/noidme-git/NamusKit/relay/search/rank"
)

// trials is how many cases each property checks.
const trials = 500

// vocabulary are the words generated documents and queries hold: few, so words repeat and documents share them.
var vocabulary = []string{"drill", "cordless", "saw", "blue", "bike", "used", "new", "boxed", "steel", "red", "chair",
	"lamp"}

// corpus is generated documents, with the Stats an index would give for them.
type corpus struct {
	docs  []doc.Doc
	stats rank.Stats
}

// generate makes a corpus of n documents, each published in the 60 days before now, with 0 to 8 words in each field.
func generate(random *rand.Rand, n int, now time.Time) corpus {
	c := corpus{stats: rank.Stats{Docs: n, Frequencies: map[string]int{}, Lengths: map[doc.Field]float64{}}}
	for index := range n {
		d := doc.Doc{ID: id(index), Published: now.Add(-time.Duration(random.IntN(60*24)) * time.Hour),
			Words: map[doc.Field][]string{}}
		held := map[string]bool{}
		for _, field := range doc.Fields() {
			for range random.IntN(9) {
				word := vocabulary[random.IntN(len(vocabulary))]
				d.Words[field] = append(d.Words[field], word)
				held[word] = true
			}
			c.stats.Lengths[field] += float64(len(d.Words[field])) / float64(n)
		}
		for word := range held {
			c.stats.Frequencies[word]++
		}
		c.docs = append(c.docs, d)
	}
	return c
}

// query is one to four of the vocabulary's words, each once.
func query(random *rand.Rand) []string {
	var words []string
	for range 1 + random.IntN(4) {
		if word := vocabulary[random.IntN(len(vocabulary))]; !slices.Contains(words, word) {
			words = append(words, word)
		}
	}
	return words
}

// copied is d with words of its own, so changing them leaves d as it was.
func copied(d doc.Doc) doc.Doc {
	d.Words = maps.Clone(d.Words)
	for field, words := range d.Words {
		d.Words[field] = slices.Clone(words)
	}
	return d
}

func TestMoreMatchesScoreHigherOtherThingsEqual(t *testing.T) {
	random := rand.New(rand.NewPCG(1, 2))
	now := published
	c := generate(random, 50, now)
	r := newRanker(t, params())
	checked := 0
	for range trials {
		d := c.docs[random.IntN(len(c.docs))]
		words := query(random)
		type spot struct {
			field doc.Field
			index int
		}
		var spots []spot // the places of words the query doesn't hold
		for _, field := range doc.Fields() {
			for index, word := range d.Words[field] {
				if !slices.Contains(words, word) {
					spots = append(spots, spot{field, index})
				}
			}
		}
		if len(spots) == 0 {
			continue
		}
		// One more match, in a field of the same length: one of its words that the query doesn't hold becomes one it
		// does.
		more := copied(d)
		at := spots[random.IntN(len(spots))]
		more.Words[at.field][at.index] = words[random.IntN(len(words))]
		request := rank.Request{Words: words}
		before, after := r.Score(d, request, c.stats, now), r.Score(more, request, c.stats, now)
		if !(after.BM25 > before.BM25) || rank.Compare(after, before) != -1 {
			t.Fatalf("one more %q in %s: BM25 %v became %v, and it came %d", more.Words[at.field][at.index], at.field,
				before.BM25, after.BM25, rank.Compare(after, before))
		}
		checked++
	}
	if checked < trials*4/5 {
		t.Errorf("checked %d cases of %d, want most", checked, trials)
	}
}

func TestNewerRanksHigherAtAnEqualScore(t *testing.T) {
	random := rand.New(rand.NewPCG(3, 4))
	now := published
	c := generate(random, 50, now)
	r := newRanker(t, params())
	centre := geohash.Point{Latitude: 12.9716, Longitude: 77.5946}
	orders := []rank.Order{rank.Relevance, rank.Newest, rank.PriceAscending, rank.PriceDescending, rank.Nearest}
	for range trials {
		older := c.docs[random.IntN(len(c.docs))]
		if random.IntN(2) == 0 {
			older.Price = nip99.Price{Amount: mustAmount(t, "250"), Currency: "XYZ"}
			older.Cells = []string{"tdr1w", "tdr1wx"}
		}
		newer := older
		newer.Published = older.Published.Add(time.Duration(1+random.IntN(30*24*3600)) * time.Second)
		request := rank.Request{Words: query(random), Order: orders[random.IntN(len(orders))], Centre: &centre}
		a, b := r.Score(newer, request, c.stats, now), r.Score(older, request, c.stats, now)
		if a.BM25 != b.BM25 {
			t.Fatalf("the same words scored %v and %v", a.BM25, b.BM25)
		}
		if got := rank.Compare(a, b); got != -1 {
			t.Fatalf("in %s order, the newer of two equal documents came %d", request.Order, got)
		}
	}
}

func TestCompareIsATotalOrder(t *testing.T) {
	random := rand.New(rand.NewPCG(5, 6))
	now := published
	c := generate(random, 40, now)
	r := newRanker(t, params())
	var scores []rank.Score
	for range 3 {
		request := rank.Request{Words: query(random)}
		for _, d := range c.docs {
			if random.IntN(4) == 0 {
				d.Published = time.Time{}
			}
			scores = append(scores, r.Score(d, request, c.stats, now))
		}
	}
	scores = append(scores, scores[:10]...) // some places twice
	for range trials * 4 {
		a, b, x := scores[random.IntN(len(scores))], scores[random.IntN(len(scores))], scores[random.IntN(len(scores))]
		if rank.Compare(a, b) != -rank.Compare(b, a) {
			t.Fatalf("Compare isn't antisymmetric for %+v and %+v", a, b)
		}
		samePlace := a.Value == b.Value && a.Published == b.Published && a.ID == b.ID
		if (rank.Compare(a, b) == 0) != samePlace {
			t.Fatalf("Compare ties two places, or parts one: %+v and %+v", a, b)
		}
		if rank.Compare(a, b) < 0 && rank.Compare(b, x) < 0 && rank.Compare(a, x) >= 0 {
			t.Fatalf("Compare isn't transitive for %+v, %+v and %+v", a, b, x)
		}
	}
}

func TestOnlyWordsDatePriceAndPlaceMoveAScore(t *testing.T) {
	random := rand.New(rand.NewPCG(7, 8))
	now := published
	c := generate(random, 30, now)
	r := newRanker(t, params())
	centre := geohash.Point{Latitude: 12.9716, Longitude: 77.5946}
	orders := []rank.Order{rank.Relevance, rank.Newest, rank.PriceAscending, rank.PriceDescending, rank.Nearest}
	for range trials {
		d := c.docs[random.IntN(len(c.docs))]
		d.Price = nip99.Price{Amount: mustAmount(t, "250"), Currency: "XYZ"}
		d.Cells = []string{"tdr1w", "tdr1wx"}
		// Who published it, when its version was made, its status and facets, and when it expires: none moves it.
		other := d
		other.Address.PubKey = strings.Repeat("cd", 32)
		other.Created = d.Published.Add(time.Duration(random.IntN(1000)) * time.Hour)
		other.Expires = now.Add(time.Duration(random.IntN(1000)) * time.Hour)
		other.Status, other.Hidden = "sold", true
		other.Topics, other.Labels = []string{"tools"}, []string{"power:cordless"}
		request := rank.Request{Words: query(random), Order: orders[random.IntN(len(orders))], Centre: &centre}
		if a, b := r.Score(d, request, c.stats, now), r.Score(other, request, c.stats, now); a != b {
			t.Fatalf("in %s order, %+v became %+v", request.Order, a, b)
		}
	}
}

// mustAmount reads text as a price's amount, failing the test when it isn't one.
func mustAmount(t *testing.T, text string) nip99.Amount {
	t.Helper()
	a, err := nip99.ParseAmount(text)
	if err != nil {
		t.Fatalf("ParseAmount(%q): %v", text, err)
	}
	return a
}
