package rank_test

import (
	"errors"
	"math"
	"reflect"
	"testing"

	"github.com/noidme-git/NamusKit/relay/search/doc"
	"github.com/noidme-git/NamusKit/relay/search/rank"
	"github.com/noidme-git/NamusKit/relay/strict"
)

func TestNewRefusesParamsNoRankingCanUse(t *testing.T) {
	tests := []struct {
		name   string
		change func(p *rank.Params)
		want   strict.Errors
	}{
		{"a field with no weight", func(p *rank.Params) { delete(p.Weights, doc.Location) },
			strict.Errors{{Path: "$.weights.location", Problem: rank.NoWeight}}},
		{"a field no document has", func(p *rank.Params) { p.Weights["colour"] = 1 },
			strict.Errors{{Path: "$.weights", Problem: rank.UnknownField}}},
		{"a weight of zero", func(p *rank.Params) { p.Weights[doc.Title] = 0 },
			strict.Errors{{Path: "$.weights.title", Problem: rank.BadWeight}}},
		{"a weight below zero", func(p *rank.Params) { p.Weights[doc.Summary] = -2 },
			strict.Errors{{Path: "$.weights.summary", Problem: rank.BadWeight}}},
		{"a weight that isn't a number", func(p *rank.Params) { p.Weights[doc.Content] = math.NaN() },
			strict.Errors{{Path: "$.weights.content", Problem: rank.BadWeight}}},
		{"a weight past a million", func(p *rank.Params) { p.Weights[doc.Attributes] = 1e7 },
			strict.Errors{{Path: "$.weights.attributes", Problem: rank.BadWeight}}},
		{"a k1 of zero", func(p *rank.Params) { p.K1 = 0 }, strict.Errors{{Path: "$.k1", Problem: rank.BadK1}}},
		{"an infinite k1", func(p *rank.Params) { p.K1 = math.Inf(1) },
			strict.Errors{{Path: "$.k1", Problem: rank.BadK1}}},
		{"a b above 1", func(p *rank.Params) { p.B = 1.5 }, strict.Errors{{Path: "$.b", Problem: rank.BadB}}},
		{"a b that isn't a number", func(p *rank.Params) { p.B = math.NaN() },
			strict.Errors{{Path: "$.b", Problem: rank.BadB}}},
		{"no half-life", func(p *rank.Params) { p.HalfLife = 0 },
			strict.Errors{{Path: "$.halfLife", Problem: rank.NoHalfLife}}},
		{"no orders", func(p *rank.Params) { p.Orders = nil },
			strict.Errors{{Path: "$.orders", Problem: rank.NoRelevance}}},
		{"an unknown order", func(p *rank.Params) { p.Orders = []rank.Order{rank.Relevance, "random"} },
			strict.Errors{{Path: "$.orders[1]", Problem: rank.UnknownOrder}}},
		{"an order twice", func(p *rank.Params) { p.Orders = []rank.Order{rank.Relevance, rank.Newest, rank.Newest} },
			strict.Errors{{Path: "$.orders[2]", Problem: rank.Repeated}}},
		{"every fault at once", func(p *rank.Params) { p.K1, p.B, p.Orders = -1, 2, []rank.Order{rank.Newest} },
			strict.Errors{{Path: "$.k1", Problem: rank.BadK1}, {Path: "$.b", Problem: rank.BadB},
				{Path: "$.orders", Problem: rank.NoRelevance}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			p := params()
			test.change(&p)
			_, err := rank.New(p)
			got, _ := errors.AsType[strict.Errors](err)
			if !reflect.DeepEqual(got, test.want) {
				t.Errorf("got %v, want %v", err, test.want)
			}
		})
	}
}

func TestARankerKeepsNoParamsItsCallerHolds(t *testing.T) {
	p := params()
	r := newRanker(t, p)
	before := r.Score(drill(), rank.Request{Words: []string{"drill"}}, stats(), published)
	p.Weights[doc.Title] = 100
	p.Orders[0] = rank.Newest
	after := r.Score(drill(), rank.Request{Words: []string{"drill"}}, stats(), published)
	if before != after {
		t.Errorf("changing the caller's Params changed the Ranker's scores: %+v, then %+v", before, after)
	}
}
