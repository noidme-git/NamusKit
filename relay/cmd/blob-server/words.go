package main

import (
	"maps"

	"github.com/noidme-git/NamusKit/relay/blob"
	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// ruleID is the id of a refusal by a namespace's rules (package blob) or its policy (package bloblife), as its
// X-Reason gives it after its words, such as "blob.metadata". A client maps the id to words of its own, in its user's
// language, and shows a refusal's words only for an id it doesn't know.
type ruleID string

// words are what X-Reason gives before a refusal's id: one line a client reads.
type words string

// refusalWords are the words of the refusals by rules, by their id.
type refusalWords map[ruleID]words

// otherWords are the words of a refusal by a rule the server has no words for.
const otherWords = "the request is refused"

// What a profile's words are refused with.
const (
	// unknownRefusal is words for an id that names none of the server's refusals by a rule.
	unknownRefusal strict.Problem = "no refusal of this server has this id"
	// badWords is words a client doesn't read as a reason's: empty, more than one line, or ending as a rule's
	// brackets do.
	badWords strict.Problem = "not words a client reads: one line, which doesn't end as a rule's brackets do"
)

// serverWords are the server's own words, in English, for each refusal by a rule it gives. They never repeat what a
// request held.
func serverWords() refusalWords {
	return refusalWords{
		ruleID(blob.Empty):          "the blob is empty",
		ruleID(blob.TooLarge):       "the blob is larger than this server takes",
		ruleID(blob.WrongType):      "the blob isn't a type this server takes",
		ruleID(blob.Corrupt):        "the image doesn't decode",
		ruleID(blob.Trailing):       "the image has data after its end",
		ruleID(blob.SideTooLong):    "the image is wider or taller than this server takes",
		ruleID(blob.TooManyPixels):  "the image has more pixels than this server takes",
		ruleID(blob.TooManyScans):   "the image has more scans than this server decodes",
		ruleID(blob.WithMetadata):   "the image carries metadata: remove it before uploading",
		ruleID(blob.AuthMismatch):   "the authorization is for another blob",
		ruleID(blob.HeaderMismatch): "X-SHA-256 names another blob",
		ruleID(blob.UnknownHost):    "this server keeps no blobs for this host",
		ruleID(bloblife.Banned):     "this blob is banned on this server",
		ruleID(bloblife.BannedKey):  "this key is banned on this server",
		ruleID(bloblife.OwnersFull): "this blob has as many owners as this server keeps",
		ruleID(bloblife.NotOwner):   "only an owner of this blob deletes it",
		ruleID(bloblife.NoReports):  "this server takes no reports",
		ruleID(bloblife.BadReport):  "this isn't a signed report naming blobs that this server takes",
		ruleID(bloblife.NotHeld):    "this server holds none of the blobs the report names",
	}
}

// UnmarshalText reads the id of a refusal by a rule the server gives, and refuses any other with unknownRefusal.
func (id *ruleID) UnmarshalText(text []byte) error {
	if _, given := serverWords()[ruleID(text)]; !given {
		return unknownRefusal
	}
	*id = ruleID(text)
	return nil
}

// UnmarshalText reads words a client reads as a reason's, as package nostr reads them: one line, not empty, which
// doesn't end as a rule's brackets do, so they read the same with the id after them. It refuses any others with
// badWords.
func (w *words) UnmarshalText(text []byte) error {
	if (nostr.Reason{Code: nostr.CodeError, Words: string(text)}).Validate() != nil {
		return badWords
	}
	*w = words(text)
	return nil
}

// with is w with given's words in place of w's for the ids given names.
func (w refusalWords) with(given refusalWords) refusalWords {
	merged := maps.Clone(w)
	maps.Copy(merged, given)
	return merged
}

// of are the words of the refusal by the rule id names: otherWords where w has none.
func (w refusalWords) of(id ruleID) string {
	if text, given := w[id]; given {
		return string(text)
	}
	return otherWords
}
