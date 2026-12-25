// Package notices writes what a relay's operator tells people about its moderators' decisions: privately, to the
// people a case is about, and in public, to everyone's apps, always from the operator's key.
//
//   - Notices writes the private notices: an author's notice (AuthorNotice), that what they posted was removed, held
//     or approved, and a reporter's update (ReporterUpdate), that their report is acknowledged, or what was done.
//     Each is a private chat message (NIP-17, kind 14), gift-wrapped (NIP-59) through the operator's mailbox, with
//     the ticket's tags a moderation-aware app reads: the ticket and its state, the due time, the record's digest,
//     and for a decision its outcome, date and reason, and the appeal it offers, with its deadline and the route
//     outside the operator. Any other app shows its words. TicketUpdate is the coding those tags follow, the
//     reporter's device's own: its Rumor writes any update the device reads, such as a failed ticket's.
//   - Label writes the operator's public label for a plan's label step (NIP-32, kind 1985): removed, held or
//     warning, in the operator's namespace, on what the step names; and Unlabel the deletion (NIP-09) of those an
//     unlabel step withdraws.
//   - Bulletin is the operator's reminder of its rules, a long-form post (NIP-23), with the Publication its journal
//     records.
//   - DecisionPush asks the operator's push relay to wake an author's device when a notice of a decision waits for
//     them: a PushRequest in the page's decision template, through the pass the author gave the operator when they
//     posted, which the caller sends with package pushclient.
//
// For example:
//
//	n, err := notices.New(mailbox, notices.Options{Templates: os.DirFS("notices"), Fallback: []string{"en"}})
//	wrap, err := n.AuthorNotice(ctx, notices.Notice{Case: c, Outcome: step.Outcome, Why: plan.Why,
//		To: step.Keys[0], Language: language, At: at}) // the caller publishes the wrap
//	push, err := n.DecisionPush(c, pass) // when the author gave the operator a pass
//	answer, err := client.Send(ctx, push.Op, push.Fields) // a pushclient.Client
//
// The words are the page's: a text/template file for each notice in each of its languages, which New reads once and
// refuses unless every template writes every notice. A notice goes in the language its subject's tag finds, or else
// in each fallback language, and a removal's reason in its title from the operator's catalogue. No words of an app's
// are in the package.
//
// A decision's reason travels only in its private notices: a public label says only removed, held or warning. An
// author's notice carries nothing of the report itself, such as its digest, or of who made it. A notice names its
// case by its ticket number alone, which reveals nothing of the case to someone who has it. A decision push says
// only that a notice waits: nothing of the decision, of the author's key, or of the ticket number, which a reporter
// works out from their report; its collapse ID is made from the ticket number under the author's pass, which no
// reporter holds.
// Errors name the rule a value breaks, never the value.
//
// The same notice, label, deletion or bulletin, given the same time, is the same message or event, by the same ID,
// so a step that runs again sends one its reader has already; and a case's decision pushes ask for one collapse ID,
// so its device shows one alert for them. Nothing here runs a clock, logs, or does I/O but through the files, mailbox
// and signer it's given.
//
// Level: molecule.
package notices
