// Package holds decides when a relay operator's moderation service holds what a report is about at once, before a
// person has looked at it, and says what such a hold does: the automatic holds, and the path of the cases the law
// asks to be filed with an authority.
//
// A Rule says which reports hold their subject: those for the catalogue's reasons it names, on the clock classes it
// names, about a subject in the areas it names, once enough distinct reporters who count have made one within its
// window. A reporter counts only when they were logged in and attested, their key old enough when they reported, and
// within the rule's rate; reports from newer keys count for nothing, so a crowd of fresh keys can't take down someone
// else's post. A reporter the operator gives standing holds on their own. A rule that asks for no reporters holds on
// the report alone, whoever made it, even one who stayed unknown: it's for a reason any one report must hold on, such
// as one a person may make without saying who they are. A class whose clock is short otherwise takes a rule of one
// reporter or more, with a window and a limit, so its reporter must be attested, within their rate and their key old
// enough.
//
// Decide gives the first rule that holds a report, and Rule.Hold what that hold does, as a plan (package plans): it
// hides the subject's live events at once, keeping them in the hold store; quarantines the photos they name, when the
// rule says so; and moves the case to held. A Hold carries its rule's name, which the moderation service journals
// with the plan, and the staff queue its case goes to. A hold never lapses on its own: a person decides the case
// within its clock, and approves what's held or takes it down.
//
// A Filing is the package of a case, decided by a takedown, that an operator files with an authority within a set
// time of the removal: the case's ticket, class and reason, what was removed, by ID and hash, the key that posted
// it, the times, and when the filing is due, by a clock in the operator's table. It never names the reporter.
//
// Rules are page data, which an operator sets with counsel; nothing here gives one, so nothing is held until a page
// names a rule. Rules reads a page's rules strictly, through package strict.
//
// It works on values only: no I/O, no logging, and no clock; the time comes in as a value.
//
// Level: molecule.
package holds
