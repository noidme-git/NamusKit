package bloblife

import (
	"slices"
	"strings"
	"time"

	"github.com/noidme-git/NamusKit/relay/contract"
)

// Record is what a server keeps about one blob beside its bytes. A Lifecycle makes it and changes it; the server
// stores it as it is given. The zero Record is no blob, as the server has for a hash it holds nothing of: Upload
// takes it for a new blob's, and every other decision on it, as a step of moderation's run again after the blob
// went, comes back with it as it is and no effects, or refuses it as it would any record it doesn't take (Delete,
// Decide).
type Record struct {
	// Blob names the blob: its hash, its type and its size.
	Blob contract.BlobRef
	// Owners are the keys that uploaded the blob and haven't deleted it, as 64 lowercase hex digits each, once each,
	// sorted ascending, as a Lifecycle returns them. A decision finds an owner in any order, so a store that rebuilds
	// the record in another loses none, and the next change sorts them again.
	Owners []string
	// Stored is when the blob was first uploaded, as its Descriptor gives it and its Lifetime counts from.
	Stored time.Time
	// LastUploaded is when the blob was last uploaded, by a new owner or one again: Stored, until another upload comes.
	// Each upload gives its uploader time to name the blob, so the orphan clock of a blob no live event has ever named
	// counts from it, and so does the unused clock of one named before, when it came after the last name. It never
	// moves back.
	LastUploaded time.Time
	// Safety is where the blob stands in its safety check.
	Safety contract.SafetyState
	// Label names what a classifier found in a flagged or blocked blob, as a reason ID: its label, or, for one that
	// is none, FlaggedReasonID or BlockedReasonID, by its state. It is a flag's reason, and for either the label whose
	// clock class its ticket takes; empty for nothing.
	Label string
	// Quarantined says the server serves the blob to no one and keeps its bytes for a moderator.
	Quarantined bool
	// NextCheck is when the classifier is asked about the pending blob next, after a check that reached no verdict;
	// zero for at once.
	NextCheck time.Time
	// Tries counts the checks in a row that reached no verdict, from which the wait before the next grows.
	Tries int
	// Referenced is when a live event last named the blob; zero for never.
	Referenced time.Time
	// Holds are the tickets that hold the blob, by their names, once each, sorted ascending, as a Lifecycle returns
	// them; as with Owners, a decision finds one in any order.
	Holds []string
}

// added is list with value, which it doesn't hold, sorted ascending, as Record keeps its Owners and Holds: a new
// slice, so the record a caller passed in is never changed.
func added(list []string, value string) []string {
	return slices.Sorted(slices.Values(append(slices.Clone(list), value)))
}

// removed is list without value, sorted ascending, as Record keeps its Owners and Holds: a new slice, so the record a
// caller passed in is never changed.
func removed(list []string, value string) []string {
	return slices.Sorted(slices.Values(slices.DeleteFunc(slices.Clone(list), func(item string) bool {
		return item == value
	})))
}

// none reports whether the record is of no blob, as the zero Record is: it names no hash.
func (r Record) none() bool {
	return r.Blob.Hash == ""
}

// later is the later of a and b.
func later(a, b time.Time) time.Time {
	if b.After(a) {
		return b
	}
	return a
}

// IsHeld reports whether the blob is kept for a moderator, past every retention clock: a ticket holds it, or it's
// quarantined, as a flagged or blocked blob is until a moderator decides it or a takedown deletes it.
func (r Record) IsHeld() bool {
	return len(r.Holds) > 0 || r.Quarantined
}

// Effects are what the server carries out after a decision, beyond keeping the record it returns.
type Effects struct {
	// Draft is a ticket about the blob for the moderators, which the server hands to the moderation worker; nil for
	// none.
	Draft *contract.TicketDraft
	// Removal, when it isn't empty, says why the server deletes the blob's bytes and its record now.
	Removal Removal
	// Purge says the server no longer serves a blob it may have served, deleted or quarantined: it drops the copies a
	// cache keeps of the blob's URLs (Record.URLs) through its contract.CachePurger, last, once it has stored the
	// record or deleted the bytes, so no request in between fills the cache again; and again, later, until the purge
	// succeeds. Those URLs are every copy only while the server lets a cache keep one at no other URL, as
	// Record.URLs says.
	Purge bool
}

// removing is the effects of deleting a blob now, for why: its bytes and record deleted, and its copies purged.
func removing(why Removal) Effects {
	return Effects{Removal: why, Purge: true}
}

// draft is a ticket draft about record's blob for the moderators, for reason, of class, from source, written at now,
// naming refs and then each of the blob's owners refs doesn't name, by their keys.
func draft(record Record, reason, class, source string, now time.Time, refs []contract.Ref) contract.TicketDraft {
	for _, owner := range record.Owners {
		if ref := (contract.Ref{Type: contract.RefKey, Value: owner}); !slices.Contains(refs, ref) {
			refs = append(refs, ref)
		}
	}
	return contract.TicketDraft{Subject: contract.Ref{Type: contract.RefBlob, Value: record.Blob.Hash},
		ReasonID: reason, Class: class, Source: source, At: now, Refs: refs}
}

// classOf is the clock class of a ticket about a blob of label, a classifier's or a report's type: the one the
// policy's Classes give it, or its DefaultClass.
func (l *Lifecycle) classOf(label string) string {
	if class, named := l.policy.Classes[label]; named {
		return class
	}
	return l.policy.DefaultClass
}

// Descriptor is a blob as a server describes it to a client (BUD-02), as its JSON gives it.
type Descriptor struct {
	// URL is where the server serves the blob.
	URL string `json:"url"`
	// SHA256 is the blob's hash, as 64 lowercase hex digits.
	SHA256 string `json:"sha256"`
	// Size is the blob's length in bytes.
	Size int64 `json:"size"`
	// Type is the blob's media type.
	Type string `json:"type"`
	// Uploaded is when the blob was first uploaded, in seconds since 1970 began.
	Uploaded int64 `json:"uploaded"`
}

// Descriptor describes the blob as server serves it: server is the namespace's origin, such as
// "https://blobs.example", which its configuration checks. The URL is the origin, then the hash, then, for an image
// a client opens by its name, the extension of its type: ".jpg" for a JPEG and ".png" for a PNG.
func (r Record) Descriptor(server string) Descriptor {
	url := r.address(server) + extension(r.Blob.Type)
	return Descriptor{URL: url, SHA256: r.Blob.Hash, Size: r.Blob.Size, Type: r.Blob.Type, Uploaded: r.Stored.Unix()}
}

// URLs are the URLs at which a cache may keep a copy of the blob, at each of origins, its namespace's, as Descriptor
// takes one: the origin and the hash, and for a type with an extension, that URL with its extension too, the
// descriptor's. They're what a purge drops, and so every copy only while the server lets a cache keep one nowhere
// else. BUD-01 has a server answer with a blob at any extension a client gives, so the server marks an answer
// cacheable only at one of these URLs, as it finds the request's among them: at another extension, with a query, or
// with the hash in capitals, it answers, with the blob or none, under Cache-Control: no-store. A record of no blob
// has none.
func (r Record) URLs(origins ...string) []string {
	if r.none() {
		return nil
	}
	var urls []string
	for _, origin := range origins {
		urls = append(urls, r.address(origin))
		if extension := extension(r.Blob.Type); extension != "" {
			urls = append(urls, r.address(origin)+extension)
		}
	}
	return urls
}

// address is the blob's URL at origin without an extension: the origin, then the hash.
func (r Record) address(origin string) string {
	return strings.TrimSuffix(origin, "/") + "/" + r.Blob.Hash
}

// extension is the extension a URL of a blob of mediaType ends in: none for a type no client opens by its name.
func extension(mediaType string) string {
	switch mediaType {
	case "image/jpeg":
		return ".jpg"
	case "image/png":
		return ".png"
	}
	return ""
}
