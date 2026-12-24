package intake

import "github.com/noidme-git/NamusKit/relay/strict"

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
)
