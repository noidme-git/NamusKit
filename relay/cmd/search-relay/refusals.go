package main

import (
	"errors"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/search/index"
	"github.com/noidme-git/NamusKit/relay/search/query"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// refusal is why the search relay refuses what a client sent: the rule its reason names, by the id a client maps to
// words of its own, and a profile's words name.
type refusal string

// The search relay's refusals.
const (
	// readOnly is an event a client publishes: the relay takes none.
	readOnly refusal = "search.read-only"
	// unreadable is a message the relay can't read, and that names no subscription it could close.
	unreadable refusal = "search.message"
	// unsupported is a message the relay doesn't take, such as an AUTH or a NEG-OPEN.
	unsupported refusal = "search.unsupported"
	// badFilter is a request with a filter the relay can't read, or none.
	badFilter refusal = "search.filter"
	// tooManyWords is a search with more words than the profile's query limits allow.
	tooManyWords refusal = "search.words"
	// tooManyExtensions is a search with more extensions than the profile's query limits allow.
	tooManyExtensions refusal = "search.extensions"
	// badExtension is an extension given a value it doesn't read, or given twice.
	badExtension refusal = "search.extension"
	// needsNear is an extension that needs a place, which near: gives, in a search without one.
	needsNear refusal = "search.near"
	// tooWide is an area wider than the profile's query limits cover.
	tooWide refusal = "search.area"
	// tooCostly is a search whose narrowest lists hold more postings than the profile's index limits let one scan.
	tooCostly refusal = "search.cost"
	// failed is a search that failed in a way the relay doesn't name.
	failed refusal = "search.error"
)

// everyRefusal lists every refusal the relay gives, so a program can name a counter for each before it counts.
func everyRefusal() []refusal {
	return []refusal{readOnly, unreadable, unsupported, badFilter, tooManyWords, tooManyExtensions, badExtension,
		needsNear, tooWide, tooCostly, failed}
}

// wording is r's code and the relay's own words for it; false for a refusal the relay doesn't give.
func (r refusal) wording() (nostr.Code, string, bool) {
	switch r {
	case readOnly:
		return nostr.CodeBlocked, "this relay is read-only", true
	case unreadable:
		return nostr.CodeInvalid, "a message this relay can't read", true
	case unsupported:
		return nostr.CodeUnsupported, "a message this relay doesn't take", true
	case badFilter:
		return nostr.CodeInvalid, "a filter this relay can't read", true
	case tooManyWords:
		return nostr.CodeRestricted, "too many words in one search", true
	case tooManyExtensions:
		return nostr.CodeRestricted, "too many extensions in one search", true
	case badExtension:
		return nostr.CodeInvalid, "an extension with a value this relay can't read", true
	case needsNear:
		return nostr.CodeInvalid, "an extension that needs a place, given by near:", true
	case tooWide:
		return nostr.CodeRestricted, "an area wider than this relay searches", true
	case tooCostly:
		return nostr.CodeRestricted, "a search too costly for this relay", true
	case failed:
		return nostr.CodeError, "the search failed", true
	}
	return "", "", false
}

// unknownRefusal is words for a refusal the search relay doesn't give.
const unknownRefusal strict.Problem = "a refusal the search relay doesn't give"

// UnmarshalText reads a refusal the relay gives, by its id, as a profile's words name it, and refuses any other with
// unknownRefusal.
func (r *refusal) UnmarshalText(text []byte) error {
	if _, _, known := refusal(text).wording(); !known {
		return unknownRefusal
	}
	*r = refusal(text)
	return nil
}

// reasons are how the relay words its refusals under its profile.
type reasons struct {
	// ruleRefs says a refusal names its rule, and the extension it's about as the rule's field; false keeps the text
	// a relay sent before it named its rules, its code and words alone.
	ruleRefs bool
	// words word the refusals the profile words; the rest have the relay's own.
	words map[refusal]string
}

// reason is r as the relay sends it, about the extension field, or about none when field is empty: r's code, the
// profile's words for it or else the relay's, and unless the profile keeps the text a relay sent before it named its
// rules, r as the rule and field as its field.
func (w reasons) reason(r refusal, field string) nostr.Reason {
	code, words, _ := r.wording()
	if given, found := w.words[r]; found {
		words = given
	}
	if !w.ruleRefs {
		return nostr.Reason{Code: code, Words: words}
	}
	return nostr.Reason{Code: code, Words: words, Rule: string(r), Field: field}
}

// refusalOf is why the relay refuses a search that failed with err, as the query's parser or the index refuse one,
// and the extension it's about, if any: a key the parser reads, never a value a client wrote.
func refusalOf(err error) (refusal, string) {
	var extension query.ExtensionError
	isExtension := errors.As(err, &extension)
	switch {
	case errors.Is(err, query.ErrTooManyWords):
		return tooManyWords, ""
	case errors.Is(err, query.ErrTooManyExtensions):
		return tooManyExtensions, ""
	case errors.Is(err, index.ErrTooCostly):
		return tooCostly, ""
	case isExtension && errors.Is(err, query.ErrNeedsNear):
		return needsNear, extension.Key
	case isExtension && errors.Is(err, query.ErrTooWide):
		return tooWide, extension.Key
	case isExtension:
		return badExtension, extension.Key
	}
	return failed, ""
}
