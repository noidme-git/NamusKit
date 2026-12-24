// Package cases holds a relay operator's moderation cases as values: what a case is about and where it stands, the
// moves its states allow, the ticket number a person quotes for it, and the clocks that say when it's due.
//
// A Case is a report, a grievance, a data-rights request, an order, an appeal or an incident. It names its subject
// (an event, an address, a blob or a key), the catalogue's reason and the clock class it runs on, and holds only
// references into a sealed store for the reporter and the evidence, never the material itself, so a case can be
// written to a journal or a log of moves without carrying personal data. Its trail is every state it has been in,
// with the time it moved there: it opens received, and each step is a move the states allow.
//
// Its JSON is read strictly, through package strict: every key exactly, none twice, every value of its type and
// shape, at once, each refusal at its JSON path. A case is written as ParseCase reads it, and refused on writing
// when ParseCase would refuse it, so a journal never holds a case it can't read back.
//
// Clocks are data, never code: a Table names each class's Clock, which an operator's page sets with counsel, and the
// table the package gives is empty, so a case runs on no clock until a page names one. Scan says which of the open
// cases' clocks have come to their points to warn and to page, and which have been missed, leaving out the alerts
// already sent, so each point is told once.
//
// A Rota says who an alert goes to: the shifts of the operator's on-call, on the clocks of its time zone, and a route
// for each level of alert, to the on-call, to recipients it names, or both. It's data an operator's page sets, as the
// clocks are; nothing here gives one, and it holds names the operator's notifiers know, never an address.
//
// It works on values only: no I/O, no logging, and no clock of its own; the time comes in as a value.
//
// Level: atom.
package cases
