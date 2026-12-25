package rank_test

import (
	"encoding/json"
	"reflect"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/search/doc"
	"github.com/noidme-git/NamusKit/relay/search/rank"
)

func TestExplainGivesTheParametersAsData(t *testing.T) {
	got := newRanker(t, params()).Explain()
	want := rank.Explanation{
		Weights: []rank.Weight{{Field: doc.Title, Weight: 3}, {Field: doc.Summary, Weight: 2},
			{Field: doc.Content, Weight: 1}, {Field: doc.Location, Weight: 1}, {Field: doc.Attributes, Weight: 1}},
		K1:              1.2,
		B:               0.75,
		Recency:         "published_at",
		HalfLifeSeconds: 864000,
		Orders:          []rank.Order{rank.Relevance, rank.Newest, rank.PriceAscending, rank.PriceDescending, rank.Nearest},
		Ties:            []string{"published_at", "id"},
	}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("got  %+v\nwant %+v", got, want)
	}
	published, err := json.Marshal(got)
	if err != nil {
		t.Fatal(err)
	}
	const wantJSON = `{"weights":[{"field":"title","weight":3},{"field":"summary","weight":2},` +
		`{"field":"content","weight":1},{"field":"location","weight":1},{"field":"attributes","weight":1}],` +
		`"k1":1.2,"b":0.75,"recency":"published_at","halfLifeSeconds":864000,` +
		`"orders":["relevance","new","price-asc","price-desc","near"],"ties":["published_at","id"]}`
	if string(published) != wantJSON {
		t.Errorf("published as\n%s\nwant\n%s", published, wantJSON)
	}
}

// TestExplainNamesEveryParameterScoreUses changes each of the Params' fields in turn, and checks that the change
// moves both the explanation and a score: so every parameter a score uses is explained. A field added to Params
// fails the test until it has a change here, which its explanation must then show.
func TestExplainNamesEveryParameterScoreUses(t *testing.T) {
	now := published.Add(10 * day)
	changes := map[string][]struct {
		name    string
		change  func(p *rank.Params)
		request rank.Request // a request whose score the change moves
	}{
		"Weights": {
			{"title", func(p *rank.Params) { p.Weights[doc.Title] = 4 }, rank.Request{Words: []string{"cordless"}}},
			{"summary", func(p *rank.Params) { p.Weights[doc.Summary] = 5 }, rank.Request{Words: []string{"used"}}},
			{"content", func(p *rank.Params) { p.Weights[doc.Content] = 2 }, rank.Request{Words: []string{"charger"}}},
			{"location", func(p *rank.Params) { p.Weights[doc.Location] = 2 },
				rank.Request{Words: []string{"riverside"}}},
			{"attributes", func(p *rank.Params) { p.Weights[doc.Attributes] = 2 },
				rank.Request{Words: []string{"boxed"}}},
		},
		"K1":       {{"k1", func(p *rank.Params) { p.K1 = 2 }, rank.Request{Words: []string{"cordless"}}}},
		"B":        {{"b", func(p *rank.Params) { p.B = 0.5 }, rank.Request{Words: []string{"charger"}}}},
		"HalfLife": {{"half-life", func(p *rank.Params) { p.HalfLife = config.Duration(20 * day) }, rank.Request{}}},
		"Orders": {{"orders", func(p *rank.Params) { p.Orders = slices.DeleteFunc(p.Orders, isNewest) },
			rank.Request{Order: rank.Newest, Words: []string{"drill"}}}},
	}
	fields := reflect.TypeFor[rank.Params]()
	for index := range fields.NumField() {
		name := fields.Field(index).Name
		if len(changes[name]) == 0 {
			t.Errorf("Params.%s has no change here: a parameter a score may use, which Explain must show", name)
		}
	}
	base := newRanker(t, params())
	for field, cases := range changes {
		for _, c := range cases {
			t.Run(field+"/"+c.name, func(t *testing.T) {
				p := params()
				c.change(&p)
				changed := newRanker(t, p)
				if reflect.DeepEqual(changed.Explain(), base.Explain()) {
					t.Errorf("the explanation doesn't show the change")
				}
				before, after := base.Score(drill(), c.request, stats(), now), changed.Score(drill(), c.request, stats(), now)
				if before == after {
					t.Errorf("the change moves no score: %+v", after)
				}
			})
		}
	}
}

// isNewest reports whether order is Newest.
func isNewest(order rank.Order) bool {
	return order == rank.Newest
}
