package main

import (
	"cmp"
	"errors"
	"io/fs"
	"maps"
	"slices"
	"strings"
	"time"

	"github.com/noidme-git/NamusKit/relay/catalogue"
	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/fold"
	"github.com/noidme-git/NamusKit/relay/gate/budget"
	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/search/doc"
	"github.com/noidme-git/NamusKit/relay/search/index"
	"github.com/noidme-git/NamusKit/relay/search/query"
	"github.com/noidme-git/NamusKit/relay/search/rank"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// profileVersion is the version of the search profile this relay reads: its "v".
const profileVersion = 1

// What a profile is refused with, beside what strict, package config and the packages that read its sections refuse.
// Each says what the value must be, and never repeats it.
const (
	unknownVersion      strict.Problem = "a version of the search profile this relay doesn't read: 1"
	missing             strict.Problem = "missing: the profile must give it"
	unknownReference    strict.Problem = "no file beside the profile by that name that can be read"
	badIndexLimits      strict.Problem = "limits the index can't keep: give docs, tombstones and postings"
	badQueryLimits      strict.Problem = "limits no query can keep"
	noFiltersPerRequest strict.Problem = "no filtersPerRequest: a search relay runs at most this many filters a request"
	noMaxLimit          strict.Problem = "no maxLimit: a search relay serves each filter at most this many events"
	writeBudget         strict.Problem = "a budget for writes, on a relay that takes none"
	badWords            strict.Problem = "words a refusal can't hold: one line, not ending as a rule's brackets do"
)

// profileFile is a search relay's profile, as strict reads it, in a JSON file beside the instance file:
//
//	{
//	  "v": 1,
//	  "catalogue": "@catalogue.json",
//	  "doc": {"kinds": [30402], "hide": ["sold"]},
//	  "rank": {"weights": {"title": 3, "summary": 2, "content": 1, "location": 1, "attributes": 1}, "k1": 1.2,
//	    "b": 0.75, "halfLife": "14d", "orders": ["relevance", "new", "price-asc", "price-desc", "near"]},
//	  "index": {"docs": 100000, "tombstones": 100000, "postings": 100000},
//	  "query": {"words": 16, "extensions": 16, "area": {"cells": 64, "shortest": 3, "longest": 6}},
//	  "budget": {"maxLimit": 100, "connectionsPerNetwork": 30, "filtersPerRequest": 10,
//	    "readsPerNetwork": {"count": 60, "per": "20s"}},
//	  "maxMessage": 65536,
//	  "reasons": {"ruleRefs": true},
//	  "words": {"search.read-only": "this relay only searches", "budget.reads": "searching too fast"}
//	}
//
// "catalogue" names the catalogue file beside the profile whose namespace a listing's labels are read in (package
// catalogue). "doc" says which kinds the relay searches and which statuses it hides until a search asks for them
// (doc.Spec); "rank", how it orders what it finds (rank.Params); "index", the most documents and tombstones it holds
// and the most postings one search may scan (index.Limits), each required, as what fits is the operator's box to say;
// and "query", the most words, extensions and cells one search may hold (query.Limits), each at its default when left
// out. "budget" bounds what a client reads, in package budget's form: its filtersPerRequest, required, is the most
// filters one read holds, each a search; its maxLimit, required, the most events each filter is served, and what one
// that asks for no limit is served; the rest, each off when left out, bound the connections each network and site
// hold, the values one filter holds, and how often each network and site reads (budgets); a budget for writes is
// refused, as the relay takes none. "maxMessage" is the longest message a client may send, in bytes: required.
// "reasons" says whether a refusal names its rule, as it does when left out; and "words" word the relay's refusals,
// by their ids: its own (refusal), and those of its budget it gives (budgetRefusals).
//
// Bound: fixed, as the file gives its words, one at most for each refusal the relay gives.
type profileFile struct {
	V          int                      `json:"v"`
	Catalogue  config.Ref               `json:"catalogue"`
	Doc        doc.Spec                 `json:"doc"`
	Rank       rank.Params              `json:"rank"`
	Index      index.Limits             `json:"index"`
	Query      query.Limits             `json:"query"`
	Budget     budget.Limits            `json:"budget"`
	MaxMessage config.Size              `json:"maxMessage"`
	Reasons    *reasonsFile             `json:"reasons"`
	Words      map[wordedRefusal]string `json:"words"`
}

// reasonsFile is a profile's "reasons": whether a refusal names its rule.
type reasonsFile struct {
	RuleRefs *bool `json:"ruleRefs"`
}

// profile is a search relay's profile as the relay serves by it: the parts it makes, once read and checked. Nothing
// changes it once made, so goroutines share it.
type profile struct {
	// builder makes the documents of the events the relay holds.
	builder doc.Builder
	// kinds are the kinds the builder makes documents of, in order: those the relay follows, with requests to delete.
	kinds []nostr.Kind
	// parser reads the clients' searches.
	parser query.Parser
	// ranker orders what the index finds.
	ranker rank.Ranker
	// indexLimits bound what the index holds and what one search may scan.
	indexLimits index.Limits
	// limits are what a client reads within, which the relay's read budget keeps (budgets), and what each filter is
	// served (budget.Limits.ServedLimit).
	limits budget.Limits
	// maxMessage is the longest message a client may send, in bytes.
	maxMessage int64
	// reasons word the relay's refusals.
	reasons reasons
	// information is the relay's information document (NIP-11), as it serves it.
	information []byte
}

// opener reads a search relay's profile, each time reload loads it: it reads the files the profile names through
// files, as scope resolves them beside the profile; gives the relay's information document what about, the
// instance's account of the relay, says of it; and gives the index the clock now.
type opener struct {
	files fs.FS
	scope config.Scope
	about *instance.NIP11
	now   func() time.Time
}

// load reads data, the profile at the opener's scope, as the relay serves by it. It refuses, with strict.Errors
// listing every refusal at its JSON path, a file strict refuses, a value shaped like a key wherever it stands
// (config.InlineKey), and a profile that breaks one of the format's rules, each section as its own package checks
// it, at their paths under the section's: the catalogue's (catalogue.Parse), the documents' (doc.NewBuilder), the
// ranking's (rank.New), and the budget's (budget.Limits.Check). The format's rules are checked once strict takes the
// file, so a file strict refuses gives strict's refusals alone.
func (o opener) load(data []byte) (*profile, error) {
	var file profileFile
	if err := strict.DecodeFile(data, &file, config.RefuseInlineKeys()); err != nil {
		return nil, err
	}
	var check strict.Collector
	p := o.profile(file, &check)
	if err := check.Err(); err != nil {
		return nil, err
	}
	return p, nil
}

// profile checks the file against the format's rules, in the order the format gives its keys, recording each
// refusal in c, and gives the profile it reads as; one with a refusal is never used.
func (o opener) profile(f profileFile, c *strict.Collector) *profile {
	if f.V != profileVersion {
		c.Refuse("$.v", unknownVersion)
	}
	namespace := o.namespace(f.Catalogue, c)
	// With no namespace read, the documents' spec is checked under NIP-32's own, so every fault is given at once.
	builder, err := doc.NewBuilder(f.Doc, cmp.Or(namespace, "ugc"), foldKeys)
	refuseUnder(c, "$.doc", err)
	ranker, err := rank.New(f.Rank)
	refuseUnder(c, "$.rank", err)
	p := &profile{builder: builder, kinds: slices.Sorted(slices.Values(f.Doc.Kinds)), ranker: ranker,
		indexLimits: f.Index, limits: f.Budget, maxMessage: int64(f.MaxMessage)}
	if _, err := p.newIndex(o.now); err != nil {
		c.Refuse("$.index", badIndexLimits)
	}
	parser, err := query.NewParser(foldKeys, f.Query)
	if err != nil {
		c.Refuse("$.query", badQueryLimits)
	}
	p.parser = parser
	checkBudget(f.Budget, c)
	if f.MaxMessage == 0 {
		c.Refuse("$.maxMessage", missing)
	}
	p.reasons = newReasons(f.Reasons == nil || f.Reasons.RuleRefs == nil || *f.Reasons.RuleRefs, f.Words)
	checkWords(f.Words, c)
	if c.Err() == nil {
		information, err := informationDocument(o.about, ranker, parser, f.Budget, p.maxMessage)
		if err != nil {
			c.Refuse("$", strict.ValueRefused)
		}
		p.information = information
	}
	return p
}

// newIndex makes an empty index of the profile's documents, ordered by its ranking and within its limits, on the
// clock now.
func (p *profile) newIndex(now func() time.Time) (*index.Index, error) {
	return index.New(p.ranker, p.indexLimits, now)
}

// namespace reads the catalogue file names, beside the profile, and gives its namespace, or refuses it in c at
// $.catalogue: missing for none, unknownReference for one there isn't, and what catalogue.Parse refuses in it at its
// paths under $.catalogue. It gives "" for one it refuses.
func (o opener) namespace(file config.Ref, c *strict.Collector) string {
	if file == (config.Ref{}) {
		c.Refuse("$.catalogue", missing)
		return ""
	}
	target := o.scope.Resolve(file)
	data, err := fs.ReadFile(o.files, target.File)
	if target.File == "" || err != nil {
		c.Refuse("$.catalogue", unknownReference)
		return ""
	}
	read, err := catalogue.Parse(data, 0)
	if err != nil {
		refuseUnder(c, "$.catalogue", err)
		return ""
	}
	return read.Namespace()
}

// checkBudget refuses in c, at its path under $.budget, what budget.Limits.Check refuses; no filtersPerRequest, as
// the relay searches every filter of a request before it answers, a COUNT's all under its index's one lock, which
// its follower's puts wait on, so the most postings one search may scan bound a request only with the most filters it
// holds; no maxLimit, as it serves each filter a bounded number of events; and a budget for writes, as it takes none.
func checkBudget(limits budget.Limits, c *strict.Collector) {
	limits.Check(c, "$.budget")
	if limits.FiltersPerRequest == 0 {
		c.Refuse("$.budget.filtersPerRequest", noFiltersPerRequest)
	}
	if limits.MaxLimit == 0 {
		c.Refuse("$.budget.maxLimit", noMaxLimit)
	}
	writes := []struct {
		key   string
		given bool
	}{
		{"wraps", paces(limits.Wraps)},
		{"reports", paces(limits.Reports)},
		{"newKeysPerNetwork", limits.NewKeysPerNetwork != budget.Rate{}},
		{"newKeysPerSite", limits.NewKeysPerSite != budget.Rate{}},
		{"newKeysPerDevice", limits.NewKeysPerDevice != budget.Rate{}},
	}
	for _, write := range writes {
		if write.given {
			c.Refuse("$.budget."+write.key, writeBudget)
		}
	}
}

// paces reports whether a profile gives a class of writes anything: its kinds or a rate.
func paces(limit budget.WriteLimit) bool {
	return len(limit.Kinds) > 0 || limit.PerLogin != budget.Rate{} || limit.PerDevice != budget.Rate{}
}

// checkWords refuses in c, at its path under $.words, words a refusal can't hold, as the refusal is sent in them:
// none, more than one line, or words a client would read otherwise with the reason's rule left out, such as words
// that end as a rule's brackets do.
func checkWords(words map[wordedRefusal]string, c *strict.Collector) {
	worded := newReasons(true, words)
	for _, id := range slices.Sorted(maps.Keys(words)) {
		reason := worded.worded(id)
		if reason.Validate() != nil || (nostr.Reason{Code: reason.Code, Words: reason.Words}).Validate() != nil {
			c.Refuse(`$.words["`+string(id)+`"]`, badWords)
		}
	}
}

// refuseUnder records in c what a section's own package refused it with: each of a strict.Errors at its path under
// at, the section's path, as $.kinds[0] under $.doc becomes $.doc.kinds[0]; and any other error at at.
func refuseUnder(c *strict.Collector, at string, err error) {
	if err == nil {
		return
	}
	refusals, isErrors := errors.AsType[strict.Errors](err)
	if !isErrors {
		c.Refuse(at, strict.ValueRefused)
		return
	}
	for _, refusal := range refusals {
		c.Refuse(at+strings.TrimPrefix(refusal.Path, "$"), refusal.Problem)
	}
}

// foldKeys gives the search keys of the words in text, as relay/fold's tokens key them: the one key function the
// relay gives both its documents' builder and its searches' parser, so a search's words find the documents' alike.
func foldKeys(text string) []string {
	tokens := fold.Tokens(text)
	keys := make([]string, len(tokens))
	for at, token := range tokens {
		keys[at] = token.Key
	}
	return keys
}
