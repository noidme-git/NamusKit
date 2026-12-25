// Package intake takes the reports a relay's operator receives, and opens a moderation case (package cases) for
// each: the reports people send privately, as gift wraps to the operator's report key (NIP-59); those they publish,
// as signed NIP-56 reports; and the drafts the relay's own services write down (contract.TicketDraft), such as a blob
// server's reports. Each comes in through a method of its own, and each opens one case or is refused:
//
//	in, err := intake.New(intake.Options{Mailbox: reportKey, Catalogue: catalogue.Value, Cases: caseStore,
//		Material: sealedStore, Now: clock.Now, Limits: intake.DefaultLimits(), Random: rand.Reader})
//	result, err := in.Wrap(ctx, wrap, intake.Origin{})
//	result, err = in.Public(ctx, event, intake.Origin{})
//	result, err = in.Draft(ctx, draft)
//
// # A report's way in
//
// A report is read as NIP-56 reads it, with the tags the kits add to a report for an operator (ParseReport): its
// subject, its reason in the operator's catalogue, and its ID, which the case's ticket number is worked out from
// (cases.TicketNumberOf, AR21). Its ID mustn't begin with a prefix the relay's own modules make their cases' IDs with
// (cases.IsReservedID), "draft:", which the cases of drafts take, or "rights/", which those of data-rights requests
// take; and it must be a plain name, as the case store keeps it for good. Its evidence must fit the operator's limits
// (EvidenceLimits), 10 pieces and 64 KiB in all by default, or it's refused (TooMuchEvidence), as a mailbox bounds
// only the size of the wrap a report comes in. Its reason must be one the catalogue gives, for the kind of subject it
// reports, or it's refused (UnknownReason, WrongSubject): the catalogue people's devices show, which ParseCatalogue
// reads from the document the operator signs, as the kits read it. A draft's reason is the relay's own service's,
// which the catalogue doesn't list.
//
// Then the limits apply, by the key that made the report and, when the caller knows them, the device and the network it
// came from (Limits). A report whose ticket number a case holds already joins it when it's the same report sent again:
// under the same ID, about the same subject, by the same key, with the same record (Report.RecordDigest), however it
// was wrapped, mined or signed. One that's another is refused as Duplicate. A report that repeats its reporter's
// earlier one, about the same subject, for the same reason, within a day of it, joins that first one's case as Repeated
// (Repeats). Any other opens a case: the report as it came, the rumor a wrap held or the public event, with its
// details, its contact and its proofs as the reporter sent them, is kept in the operator's sealed store as
// ReportMaterial, and its case opens with a reference to it as its evidence, on the clock class its reason names. How
// to reach the reporter, the key the report came from and the contact it gave, is kept sealed too, as ReporterMaterial
// (Reporter), and the case's Reporter references it; the case itself names no one.
//
// # Anonymous reasons
//
// A reason the catalogue gives as anonymous keeps no reporter: its report comes from a key the reporter's device made
// for it alone, and its case has no Reporter, sealed or not. The repeats don't remember who made it, and the
// holds weigh it with no reporter, so it counts toward no number of reporters; only the limits count the key it came
// from, for as long as their buckets last. Its ticket updates still go to that key, which the device follows for
// the answer. Such a report that gives a contact anyway is refused (ContactOnAnonymous), so none is kept.
//
// # Refusals and errors
//
// A Result says what became of a report: Opened, Joined, Repeated, or Refused with the problem why, a strict.Problem
// that says what a report must be and never what it was. An error means intake couldn't finish, as when the case
// store fails, the context ends, or the catalogue gives no reason yet (ErrNoCatalogue), as before the program has
// read the operator's copy: the caller takes the report again later, so none is refused for want of a catalogue.
//
// # What the program does next
//
// Intake sends nothing, holds nothing and deletes nothing: a Result says what the program does next, in this order.
//
//  1. It answers the reporter at once (SR6), when Update names a key to (its To): it sends the ticket update from
//     the operator's key, gift-wrapped to that key, under the report's own ticket number. An acknowledgement, for a
//     report that opened its case or joined it while the case stands received, gives when the operator promises to
//     decide by and the digest of the report as recorded (Report.RecordDigest), which the reporter's device checks
//     against its own copy. A failed ticket, for a report refused for good once its ID was read, or one that repeats
//     an earlier report, ends the device's ticket, so the person may file again: the device's ticket moves on only
//     by the operator's word, and a report the relay took and intake refused would otherwise stay sent for good.
//  2. It moves the case to acknowledged while it stands received: after an acknowledgement, and for a draft, which
//     no reporter waits on, as a case is acknowledged before it's held (cases.CanMove).
//  3. When a rule holds the case's subject (Hold), it plans the hold with the rule's Hold, given the subject's live
//     events, and runs it: the plan's last step moves the case to held.
//  4. Last it runs Delete, which deletes the wrap the report came in, so the relay keeps no copy of it.
//
// A report refused with RateLimited gets no answer, and its wrap isn't deleted: the program takes it again after
// RetryAfter. A report or draft taken again, as when the program stopped before it was done, joins its case with
// what's still owed it: the acknowledgement while the case stands received, and the hold while it stands received or
// acknowledged.
//
// # Automatic holds
//
// The operator's hold rules (package holds) weigh each case a report or draft opens: its reason, its class, where
// its subject is, and who reported it, as the operator's records know them (Records): when it first saw their key,
// whether it gives their reports standing, and whether they came logged in from an attested device (Origin). Intake
// tells reporters apart by a keyed hash of their key, which names no one, and remembers the reports it weighed, at
// most 65,536 of them, for as long as the longest rule's window counts them, and none from before it started.
//
// It reads and writes no file and no network, keeps no log, and reads the time from the clock it's given: the
// stores and the mailbox are seams the program fills.
//
// Level: molecule.
package intake
