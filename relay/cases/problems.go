package cases

import "github.com/noidme-git/NamusKit/relay/strict"

// The problems this package finds, beside strict's own. Each is a strict.Problem: ParseCase gives them in a
// strict.Errors, at the path of the value that breaks the rule, and so does a refused write. Each says what the value
// must be, never what it was.
const (
	// NoValue is a value a case must give that it leaves out or gives as null: its ID, kind and trail, a step's
	// state and time, a subject's type and value, and a report's subject and reason; or a due object, or an
	// evidence list, given with nothing in it, which a case leaves out when it has none.
	NoValue strict.Problem = "no value"
	// BadIdentifier is an ID, a reason or a class that isn't 1 to 128 bytes of UTF-8.
	BadIdentifier strict.Problem = "not an identifier: 1 to 128 bytes of UTF-8"
	// BadKind is a kind that isn't one of a case's six, as written in lower case.
	BadKind strict.Problem = "not a kind: report, grievance, rights, order, appeal or incident"
	// BadState is a state that isn't one of a case's six, as written in lower case.
	BadState strict.Problem = "not a state: received, acknowledged, held, reviewing, decided or closed"
	// BadSubject is a subject of an unknown type, or whose value isn't of its type: an event's ID, a blob's SHA-256
	// or a key, each as 64 lowercase hex digits, or an address no event has.
	BadSubject strict.Problem = "not a subject: an event, a blob or a key as 64 lowercase hex digits, or an address"
	// BadRef is a reference into the sealed store that isn't 1 to 128 ASCII letters, digits, and - _ . or :.
	BadRef strict.Problem = "not a sealed reference: 1 to 128 ASCII letters, digits, and - _ . or :"
	// BadTime is a time that isn't whole seconds since 1970 from 0 to 2^53 − 1.
	BadTime strict.Problem = "not a time: whole seconds since 1970, from 0 to 2^53 − 1"
	// BadDue is a due time no later than the case opened.
	BadDue strict.Problem = "a due time no later than the case opened"
	// NotAMove is a step the states don't allow: a trail that doesn't open received, or a step to a state the one
	// before can't move to.
	NotAMove strict.Problem = "a move the states don't allow"
	// EarlierStep is a step at a time before the step before it.
	EarlierStep strict.Problem = "earlier than the step before"
	// AlreadyOpened is a case Open is given with a trail or due times, which only Open sets.
	AlreadyOpened strict.Problem = "a case already opened: Open sets its trail and due times"
	// NoPromise is a clock that promises neither an acknowledgement nor a resolution.
	NoPromise strict.Problem = "a clock that promises nothing: give acknowledgeWithin, resolveWithin or both"
	// NoTime is a clock's duration of no time, which the clock leaves out instead.
	NoTime strict.Problem = "a duration of no time: leave the key out for none"
	// PointTooEarly is a point to warn or page that isn't shorter than the clock's shortest promise, so it would come
	// as a case opens.
	PointTooEarly strict.Problem = "a point that isn't shorter than the clock's shortest promise"
	// PageBeforeWarning is a point to page that isn't shorter than the point to warn, so it would page first.
	PageBeforeWarning strict.Problem = "a point to page that isn't shorter than the point to warn"
	// NotATicketNumber is text that isn't a ticket number: R, and 12 symbols of Crockford's base32.
	NotATicketNumber strict.Problem = "not a ticket number: R and 12 symbols of Crockford's base32"
)
