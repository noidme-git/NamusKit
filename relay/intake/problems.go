package intake

import (
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// The problems intake refuses a report with, beside those of the packages it reads with: a wrap the report key's
// mailbox can't open (contract), a public report whose ID or signature fails (nostr), and a draft its contract
// refuses, or whose case package cases does (cases). Each is a strict.Problem, so errors.Is finds it, and each says
// what a report must be, never what it was.
const (
	// NotAReport is an event that isn't a NIP-56 report, kind 1984: one of another kind in a wrap to the report key,
	// such as a chat message, or given as a public report.
	NotAReport strict.Problem = "not a report: an event of kind 1984 (NIP-56)"
	// Malformed is a report NIP-56 doesn't read: one with no p tag; whose subject's tag holds no value of its kind,
	// such as an address of someone other than the p tag's person; or one of whose own tags does, such as a reason
	// given twice or a link that isn't absolute.
	Malformed strict.Problem = "not a report NIP-56 reads: a p tag, a subject and tags that hold values of their kinds"
	// BadKey is a report whose p tag isn't a public key: 64 lowercase hex digits.
	BadKey strict.Problem = "a p tag that isn't a public key: 64 lowercase hex digits"
	// BadEventID is a report with an e tag that isn't an event's ID: 64 lowercase hex digits.
	BadEventID strict.Problem = "an e tag that isn't an event's ID: 64 lowercase hex digits"
	// NoReportID is a report with no ID, no report tag, which its case's ticket number is worked out from.
	NoReportID strict.Problem = "a report with no ID: its report tag"
	// NoReason is a report with no reason tag, naming no reason in the operator's catalogue.
	NoReason strict.Problem = "a report with no reason: its reason tag"
	// NotPlainID is a report whose ID isn't a plain name: 1 to 128 ASCII letters, digits, and - _ . or :. A case
	// keeps its ID for good, so it takes one that can't carry a contact or a message (package casejournal).
	NotPlainID strict.Problem = "a report ID that isn't a plain name: 1 to 128 ASCII letters, digits, and - _ . or :"
	// ReservedID is a report whose ID begins with a prefix the relay's own modules make their cases' IDs with
	// (cases.IsReservedID): cases.DraftIDPrefix, as the cases of drafts do (Intake.Draft), or cases.RightsIDPrefix, as
	// those of data-rights requests do (package rights). So no report takes the ticket number of a case the relay
	// opens itself.
	ReservedID strict.Problem = `a report ID that begins as the relay's own cases' IDs do: with "` +
		cases.DraftIDPrefix + `" or "` + cases.RightsIDPrefix + `"`
	// UnknownReason is a report for a reason the operator's catalogue doesn't give.
	UnknownReason strict.Problem = "a reason the catalogue doesn't give"
	// WrongSubject is a report about a kind of subject its reason isn't for, as the catalogue says.
	WrongSubject strict.Problem = "a subject of a kind its reason isn't for"
	// ContactOnAnonymous is a report that gives a contact for a reason the catalogue gives as anonymous, which asks
	// for none: such a report keeps no way to reach its reporter, so intake keeps none of it.
	ContactOnAnonymous strict.Problem = "a contact on a report for an anonymous reason, which keeps no way to reach " +
		"its reporter"
	// Duplicate is a report or a draft whose case's ticket number another case holds (AR21): a case of another
	// report under the same ID, or of another ID whose number is the same. The reporter's device files it again,
	// under a new ID.
	Duplicate strict.Problem = "a ticket number another case holds: file it again under a new ID"
	// RateLimited is a report from a key, a device or a network the limits take no more from for now (Limits):
	// Result.RetryAfter says when they take another.
	RateLimited strict.Problem = "more reports than the limits take from one key, device or network for now"
	// TooMuchEvidence is a report that brings more evidence than the operator takes (EvidenceLimits): more pieces,
	// or more bytes in all.
	TooMuchEvidence strict.Problem = "more evidence than the operator takes: too many pieces, or too many bytes in all"
)

// The problem ParseReporter refuses a reporter's material with, beside strict's own and nostr's NotLowercaseHex for
// a key that isn't one.
const (
	// NoReporter is a reporter's material that gives no way to reach them: neither a key nor a contact.
	NoReporter strict.Problem = "a reporter with no way to reach them: a key, a contact or both"
)

// The problems ParseCatalogue refuses a catalogue's document with, beside strict's own and the ones it shares with
// package cases: an ID, a date and a clock's time that aren't one (cases.BadIdentifier, cases.BadTime and
// cases.NoTime). Each says what the document must hold, never what it held.
const (
	// NotUTF8 is a document that isn't UTF-8 text.
	NotUTF8 strict.Problem = "not UTF-8"
	// UnsupportedVersion is a document whose "v" isn't CatalogueVersion.
	UnsupportedVersion strict.Problem = `not a version this reader takes: "v" is 1`
	// NoValue is a field the format requires that the document leaves out: its "version", "issuedDate",
	// "languages" and "reasons"; a reason's "id", "title" and "subjects"; a clock's "id"; and a contact's "title".
	NoValue strict.Problem = "no value"
	// NoLanguage is a document that offers no language.
	NoLanguage strict.Problem = "no language: offer one at least"
	// BadLanguage is a language that isn't a tag: parts of 1 to 8 ASCII letters or digits, joined by hyphens.
	BadLanguage strict.Problem = "not a language tag: parts of 1 to 8 ASCII letters or digits, joined by hyphens"
	// RepeatedLanguage is a language offered twice, in any case of its ASCII letters.
	RepeatedLanguage strict.Problem = "a language offered twice, in any case of its letters"
	// NoFirstLanguage is words that don't give the first language's, which stand in for those of any other.
	NoFirstLanguage strict.Problem = "words without the first language's"
	// UnknownSubjectKind is a kind of subject that isn't one of the four.
	UnknownSubjectKind strict.Problem = "not a kind of subject: person, item, message or media"
	// UnknownAsk is an ask that isn't one of the four.
	UnknownAsk strict.Problem = "not an ask: onBehalf, contact, links or evidence"
	// NotALink is a link that isn't absolute: one with a scheme, such as https.
	NotALink strict.Problem = "not an absolute link"
	// TooMany is a list longer than its limit: the reasons or the clocks.
	TooMany strict.Problem = "more than the limit allows"
	// TooLong is text of more characters than its limit.
	TooLong strict.Problem = "more characters than the limit allows"
	// Blank is text that's empty, or white space alone.
	Blank strict.Problem = "blank: words to show, not white space alone"
	// RepeatedID is an ID another reason, or another clock, has.
	RepeatedID strict.Problem = "an ID another has"
	// MissingReason is a catalogue without one of the reasons its reader requires.
	MissingReason strict.Problem = "without a reason required"
	// UnknownClock is a reason's clock the catalogue doesn't give.
	UnknownClock strict.Problem = "a clock the catalogue doesn't give"
	// PinnedInGroup is a reason both pinned and in a group: pinned reasons come before the groups.
	PinnedInGroup strict.Problem = "a pinned reason in a group: pinned ones come before the groups"
	// AnonymousContact is an anonymous reason that asks for a way to reach its reporter.
	AnonymousContact strict.Problem = "an anonymous reason that asks for a contact"
)
