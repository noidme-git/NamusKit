package rank_test

import (
	"math"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/search/doc"
	"github.com/noidme-git/NamusKit/relay/search/rank"
)

// day is a day of 24 hours.
const day = 24 * time.Hour

// published is when the drill was first published.
var published = time.Unix(1767225600, 0).UTC()

// params are the listings template's parameters, but for a half-life of ten days, which makes a decay easy to work by
// hand.
func params() rank.Params {
	return rank.Params{
		Weights: map[doc.Field]float64{doc.Title: 3, doc.Summary: 2, doc.Content: 1, doc.Location: 1,
			doc.Attributes: 1},
		K1:       1.2,
		B:        0.75,
		HalfLife: config.Duration(10 * day),
		Orders:   []rank.Order{rank.Relevance, rank.Newest, rank.PriceAscending, rank.PriceDescending, rank.Nearest},
	}
}

// newRanker makes a Ranker with p, failing the test when it can't.
func newRanker(t *testing.T, p rank.Params) rank.Ranker {
	t.Helper()
	r, err := rank.New(p)
	if err != nil {
		t.Fatalf("New: %v", err)
	}
	return r
}

// drill is a listing's document, as relay/search/doc makes one: its version made five days after it was first
// published, which no decay reads.
func drill() doc.Doc {
	return doc.Doc{
		ID:        strings.Repeat("01", 32),
		Created:   published.Add(5 * day),
		Published: published,
		Words: map[doc.Field][]string{
			doc.Title:      {"cordless", "drill"},
			doc.Summary:    {"barely", "used"},
			doc.Content:    {"two", "batteries", "one", "charger", "drill"},
			doc.Location:   {"riverside"},
			doc.Attributes: {"cordless", "boxed"},
		},
	}
}

// stats are ten documents', two of which hold "cordless" and four "drill".
func stats() rank.Stats {
	return rank.Stats{
		Docs:        10,
		Frequencies: map[string]int{"cordless": 2, "drill": 4},
		Lengths: map[doc.Field]float64{doc.Title: 2, doc.Summary: 4, doc.Content: 10, doc.Location: 1,
			doc.Attributes: 2},
	}
}

// near reports whether got is want, to within a few units in the last place.
func near(got, want float64) bool {
	return got == want || math.Abs(got-want) <= 1e-12*math.Max(math.Abs(got), math.Abs(want))
}

// Worked by hand, with k1 = 1.2 and b = 0.75, so each field's length normaliser is 0.25 + 0.75 × length / average:
// title 1, summary 0.625, content 0.625, location 1, attributes 1.
//
//   - cordless: x = 3×1/1 (title) + 1×1/1 (attributes) = 4, idf = ln(1 + (10−2+0.5)/(2+0.5)) = ln 4.4
//     = 1.4816045409242156, and its part is idf × 4×2.2/(4+1.2) = 2.507330761564057.
//   - drill: x = 3×1/1 (title) + 1×1/0.625 (content) = 4.6, idf = ln(1 + (10−4+0.5)/(4+0.5)) = 0.8938178760220965,
//     and its part is idf × 4.6×2.2/(4.6+1.2) = 1.55955808712821.
//
// So BM25 for both is 4.066888848692267. The decay halves every half-life of ten days from published_at.
func TestScoresWorkedByHand(t *testing.T) {
	tests := []struct {
		name        string
		words       []string
		age         time.Duration
		bm25, decay float64
	}{
		{"both words, a half-life on", []string{"cordless", "drill"}, 10 * day, 4.066888848692267, 0.5},
		{"one word given twice, just published", []string{"drill", "drill"}, 0, 1.55955808712821, 1},
		{"a word it doesn't hold, two half-lives on", []string{"hammer"}, 20 * day, 0, 0.25},
		{"no words, three half-lives on", nil, 30 * day, 0, 0.125},
	}
	r := newRanker(t, params())
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got := r.Score(drill(), rank.Request{Words: test.words}, stats(), published.Add(test.age))
			if !near(got.BM25, test.bm25) || !near(got.Decay, test.decay) {
				t.Errorf("got BM25 %v and decay %v, want %v and %v", got.BM25, got.Decay, test.bm25, test.decay)
			}
		})
	}
}

func TestADocumentWithNoPublishedDateHasDecayedToNothing(t *testing.T) {
	undated := drill()
	undated.Published = time.Time{}
	got := newRanker(t, params()).Score(undated, rank.Request{Words: []string{"drill"}}, stats(), published)
	if got.Decay != 0 || !near(got.BM25, 1.55955808712821) {
		t.Errorf("got BM25 %v and decay %v, want 1.55955808712821 and 0", got.BM25, got.Decay)
	}
}

func TestUndatedMatchesComeAfterTheDatedTheBetterMatchFirst(t *testing.T) {
	now := published.Add(30 * day)
	r := newRanker(t, params())
	request := rank.Request{Words: []string{"cordless", "drill"}}
	undated := func(d doc.Doc, id string) rank.Score {
		d.Published, d.ID = time.Time{}, strings.Repeat(id, 32)
		return r.Score(d, request, stats(), now)
	}
	better, weaker := undated(drill(), "09"), undated(drillAlone(), "02")
	if rank.Compare(better, weaker) >= 0 {
		t.Errorf("with no published dates, the weaker match (BM25 %v) comes ahead of the better (BM25 %v)",
			weaker.BM25, better.BM25)
	}
	dated := r.Score(aged(drillAlone(), now, 3650*day), request, stats(), now)
	if rank.Compare(dated, better) >= 0 {
		t.Error("an undated match comes ahead of a weaker match published ten years ago")
	}
}

// drillAlone is a document that holds "drill" alone, in its title: so x = 3×1/(0.25 + 0.75×1/2) = 4.8, and its BM25
// for "cordless drill" is 0.8938178760220965 × 4.8×2.2/(4.8+1.2) = 1.5731194617988898.
func drillAlone() doc.Doc {
	return doc.Doc{ID: strings.Repeat("02", 32), Words: map[doc.Field][]string{doc.Title: {"drill"}}}
}

// aged is d published age before now.
func aged(d doc.Doc, now time.Time, age time.Duration) doc.Doc {
	d.Published = now.Add(-age)
	return d
}

func TestRelevanceIsBM25TimesTheDecay(t *testing.T) {
	now := published.Add(30 * day)
	request := rank.Request{Words: []string{"cordless", "drill"}}
	tests := []struct {
		name           string
		drill, alone   time.Duration // each one's age at now
		wantDrillFirst bool
	}{
		{"the older better match first: 4.07 × 1/2 against 1.57 × 1", 10 * day, 0, true},
		{"the newer weaker match first: 4.07 × 1/4 against 1.57 × 1", 20 * day, 0, false},
		{"the older better match first again: 4.07 × 1/4 against 1.57 × 1/2", 20 * day, 10 * day, true},
	}
	r := newRanker(t, params())
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			first := r.Score(aged(drill(), now, test.drill), request, stats(), now)
			second := r.Score(aged(drillAlone(), now, test.alone), request, stats(), now)
			if !near(second.BM25, 1.5731194617988898) {
				t.Fatalf("got BM25 %v for the drill alone, want 1.5731194617988898", second.BM25)
			}
			if got := rank.Compare(first, second) < 0; got != test.wantDrillFirst {
				t.Errorf("got the drill first %v, want %v", got, test.wantDrillFirst)
			}
		})
	}
}

func TestAValueDoesntChangeAsTimePasses(t *testing.T) {
	r := newRanker(t, params())
	request := rank.Request{Words: []string{"cordless", "drill"}}
	then := r.Score(drill(), request, stats(), published.Add(day))
	later := r.Score(drill(), request, stats(), published.Add(40*day+time.Hour))
	if then.Value != later.Value || math.IsInf(then.Value, 0) || math.IsNaN(then.Value) {
		t.Errorf("got %v, then %v, want one finite value", then.Value, later.Value)
	}
}

func TestTiesGoToTheLaterPublishedThenTheLowerID(t *testing.T) {
	now := published.Add(30 * day)
	r := newRanker(t, params())
	score := func(id string, age time.Duration, words ...string) rank.Score {
		d := aged(drill(), now, age)
		d.ID = strings.Repeat(id, 32)
		return r.Score(d, rank.Request{Words: words}, stats(), now)
	}
	tests := []struct {
		name string
		a, b rank.Score
		want int
	}{
		{"no words: the later published first", score("09", day), score("01", 2*day), -1},
		{"no words, one date: the lower ID first", score("01", day), score("09", day), -1},
		{"one match, one date: the lower ID first", score("09", day, "drill"), score("01", day, "drill"), 1},
		{"a place is its own", score("01", day, "drill"), score("01", day, "drill"), 0},
		{"no published date: after every dated match", score("09", 0, "drill"), func() rank.Score {
			d := drill()
			d.Published = time.Time{}
			return r.Score(d, rank.Request{Words: []string{"drill"}}, stats(), now)
		}(), -1},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := rank.Compare(test.a, test.b); got != test.want {
				t.Errorf("got %d, want %d", got, test.want)
			}
			if got := rank.Compare(test.b, test.a); got != -test.want {
				t.Errorf("reversed: got %d, want %d", got, -test.want)
			}
		})
	}
}
