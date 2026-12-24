package bloblife

import (
	"slices"
	"strings"
	"time"

	"github.com/noidme-git/NamusKit/relay/contract"
)

// Record is what a server keeps about one blob beside its bytes. A Lifecycle makes it and changes it; the server
// stores it as it is given. The zero Record is no blob.
type Record struct {
	// Blob names the blob: its hash, its type and its size.
	Blob contract.BlobRef
	// Owners are the keys that uploaded the blob and haven't deleted it, as 64 lowercase hex digits each, in order.
	Owners []string
	// Stored is when the blob was first uploaded.
	Stored time.Time
	// Safety is where the blob stands in its safety check.
	Safety contract.SafetyState
	// Label names what a classifier found in a flagged or blocked blob, as the reason ID its ticket gives; empty for
	// nothing.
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
	// Holds are the tickets that hold the blob, by their names, in order.
	Holds []string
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
}

// draft is a ticket draft about record's blob for the moderators, for reason, from source, written at now: of the
// clock class the policy gives reason, or its default, naming refs and then each of the blob's owners refs doesn't
// name, by their keys.
func (l *Lifecycle) draft(record Record, reason, source string, now time.Time, refs []contract.Ref) contract.TicketDraft {
	class, named := l.policy.Classes[reason]
	if !named {
		class = l.policy.DefaultClass
	}
	for _, owner := range record.Owners {
		if ref := (contract.Ref{Type: contract.RefKey, Value: owner}); !slices.Contains(refs, ref) {
			refs = append(refs, ref)
		}
	}
	return contract.TicketDraft{Subject: contract.Ref{Type: contract.RefBlob, Value: record.Blob.Hash},
		ReasonID: reason, Class: class, Source: source, At: now, Refs: refs}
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
	url := strings.TrimSuffix(server, "/") + "/" + r.Blob.Hash + extension(r.Blob.Type)
	return Descriptor{URL: url, SHA256: r.Blob.Hash, Size: r.Blob.Size, Type: r.Blob.Type, Uploaded: r.Stored.Unix()}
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
