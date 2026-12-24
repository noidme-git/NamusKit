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
	// BadZone is a rota's time zone that isn't a name the zone database has, or is Local, the machine's own zone.
	BadZone strict.Problem = "not a time zone: a name the zone database has, such as Europe/Lisbon, and not Local"
	// BadDay is a day that isn't one of the week's seven, as written in lower case.
	BadDay strict.Problem = "not a day: mon, tue, wed, thu, fri, sat or sun"
	// BadTimeOfDay is a time of day that isn't hh:mm, two digits each, from 00:00 to 23:59.
	BadTimeOfDay strict.Problem = "not a time of day: hh:mm, from 00:00 to 23:59"
	// BadRecipient is a recipient's name that isn't 1 to 128 ASCII letters, digits, and - _ . or :, so it names a
	// role the operator's notifiers know, never an address.
	BadRecipient strict.Problem = "not a recipient: 1 to 128 ASCII letters, digits, and - _ . or :"
	// BadLevel is a level that isn't one of an alert's three, as written in lower case.
	BadLevel strict.Problem = "not a level: warn, page or missed"
	// NoRecipient is a route to no one: with no recipients named, and not to the on-call.
	NoRecipient strict.Problem = "a route to no one: give to, toOnCall or both"
	// UncoveredTime is a rota whose shifts leave a time of the week with no one on call, while a route goes to the
	// on-call.
	UncoveredTime strict.Problem = "a time of the week no shift covers, while a route goes to the on-call"
)
