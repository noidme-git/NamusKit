package bloblife

import (
	"fmt"
	"slices"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// The bounds of a report a server takes, so that reading one, and the drafts it makes, cost little whoever sends it.
const (
	// MaxReportBytes is the longest a report's body may be, in bytes: 16 KiB, room for its tags and a few paragraphs
	// of details.
	MaxReportBytes = 16 << 10
	// MaxReportedBlobs is the most x tags a report may have, each naming a blob.
	MaxReportedBlobs = 16
	// MaxReportRefs is the most e and p tags a report may have, together, each naming an event or a key: as many as
	// each of its drafts names beside a blob's owners and still fits one draft (contract.MaxDraftBytes).
	MaxReportRefs = 16
)

// ReportSource is the source of the drafts a report makes, as a ticket names the part of the relay that wrote it.
const ReportSource = "blob.report"

// reportKind is a report's kind (NIP-56).
const reportKind nostr.Kind = 1984

// Report decides on a report of blobs (BUD-09): raw is the body of a PUT /report, which the server reads up to
// MaxReportBytes and a byte more, and held finds the server's record of a blob by its hash, or false for a blob it
// holds none of. It returns a ticket draft for the moderators about each blob the report names that the server holds,
// once each, in the order its x tags name them, which the server hands to the moderation worker before it answers.
// Each draft is from ReportSource, written now, for the type the report gives the blob, one of NIP-56's (nudity,
// malware, profanity, illegal, spam, impersonation or other) and other for any other or none, and of the clock class
// the policy gives that type, as it does a classifier's label. Its references are, each once and in this order: the
// report, by its ID; its author's key, who reported it; the events and keys its e and p tags name; and the keys of
// the blob's owners. No draft holds what the report says. Report remembers no report and paces none: the same report
// sent again drafts again, written then, so the server paces reports, as it does uploads.
//
// It refuses, and drafts nothing, with NoReports in a namespace whose policy takes none; with BadReport for a body
// that isn't a report the server takes: one longer than MaxReportBytes; one that isn't a report (NIP-56, kind 1984)
// as package nostr reads an event, strictly, signed by its own key; one with no x tag or more than MaxReportedBlobs,
// or more than MaxReportRefs e and p tags; or one whose x, e or p tag doesn't name a blob's hash, an event's ID or a
// key, as 64 lowercase hex digits; with BannedKey for a report by a key the ban list bans now, which it asks only
// once the signature proves the key, so a report that only claims one learns nothing of the list; and with NotHeld
// for a report of blobs the server holds none of. It checks the signature after the report's form, since that costs
// the most. Values the server should never give are refused with an error that wraps ErrInput: no held, or a record
// held gives of another blob.
func (l *Lifecycle) Report(raw []byte, held func(hash string) (Record, bool)) ([]contract.TicketDraft, error) {
	switch {
	case !l.policy.Reports:
		return nil, NoReports
	case held == nil:
		return nil, fmt.Errorf("%w: no lookup of the blobs held", ErrInput)
	}
	author, blobs, refs, err := readReport(raw)
	if err != nil {
		return nil, err
	}
	now := l.now()
	if _, banned := l.bans().Match(bans.Key, author, now); banned {
		return nil, BannedKey
	}
	var drafts []contract.TicketDraft
	for _, blob := range blobs {
		record, isHeld := held(blob.hash)
		switch {
		case !isHeld:
			continue
		case record.Blob.Hash != blob.hash:
			return nil, fmt.Errorf("%w: a record of another blob", ErrInput)
		}
		drafts = append(drafts, draft(record, blob.reason, l.classOf(blob.reason), ReportSource, now, slices.Clone(refs)))
	}
	if drafts == nil {
		return nil, NotHeld
	}
	return drafts, nil
}

// reportedBlob is a blob a report names, by its hash, with the type of report it gives it.
type reportedBlob struct {
	hash, reason string
}

// readReport reads raw as a report the server takes, as Report says, and returns its author's key, which its
// signature proves, the blobs it names, once each in its order, and the references each draft about one names before
// the blob's owners. Every refusal is BadReport.
func readReport(raw []byte) (author string, blobs []reportedBlob, refs []contract.Ref, err error) {
	if len(raw) > MaxReportBytes {
		return "", nil, nil, BadReport
	}
	event, err := nostr.ParseEvent(raw)
	if err != nil || event.Kind != reportKind {
		return "", nil, nil, BadReport
	}
	refs = []contract.Ref{{Type: contract.RefEvent, Value: event.ID}, {Type: contract.RefKey, Value: event.PubKey}}
	blobTags, refTags := 0, 0
	for _, tag := range event.Tags {
		var named contract.Ref
		switch tag[0] {
		case "x":
			blobTags++
			named.Type = contract.RefBlob
		case "e":
			refTags++
			named.Type = contract.RefEvent
		case "p":
			refTags++
			named.Type = contract.RefKey
		default:
			continue
		}
		if len(tag) > 1 {
			named.Value = tag[1]
		}
		if named.Validate() != nil || blobTags > MaxReportedBlobs || refTags > MaxReportRefs {
			return "", nil, nil, BadReport
		}
		switch {
		case named.Type != contract.RefBlob:
			if !slices.Contains(refs, named) {
				refs = append(refs, named)
			}
		case !slices.ContainsFunc(blobs, func(blob reportedBlob) bool { return blob.hash == named.Value }):
			blobs = append(blobs, reportedBlob{hash: named.Value, reason: reportType(tag)})
		}
	}
	if blobs == nil || event.Verify() != nil {
		return "", nil, nil, BadReport
	}
	return event.PubKey, blobs, refs, nil
}

// reportType is the type of report a report's tag gives what it names, its third value: one of NIP-56's types, or
// "other" for any other, or none.
func reportType(tag []string) string {
	if len(tag) > 2 {
		switch tag[2] {
		case "nudity", "malware", "profanity", "illegal", "spam", "impersonation", "other":
			return tag[2]
		}
	}
	return "other"
}
