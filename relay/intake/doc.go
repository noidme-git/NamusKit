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
// (cases.TicketNumberOf, AR21). Its ID must be a plain name, as the case store keeps it for good, and mustn't begin
// with "draft:", which the cases of drafts take. Its reason must be one the catalogue gives, for the kind of subject
// it reports, or it's refused (UnknownReason, WrongSubject): the catalogue people's devices show, which
// ParseCatalogue reads from the document the operator signs, as the kits read it. A draft's reason is the relay's
// own service's, which the catalogue doesn't list.
//
// Then the limits apply, by the key that made the report and, when the caller knows them, the device and the network
// it came from (Limits). A report whose ticket number a case holds already joins it when it's the same report sent
// again, and is refused as Duplicate when it's another, so its reporter files it again under a new ID. A report that
// repeats its reporter's earlier one, about the same subject, for the same reason, within a day of it, joins that
// first one's case as Repeated (Repeats). Any other opens a case: the report as it came, the rumor a wrap held or the
// public event, with its details, its contact and its proofs as the reporter sent them, is kept in the operator's
// sealed store as ReportMaterial, and its case opens with a reference to it as its evidence, on the clock class its
// reason names. The case names no reporter.
//
// # Refusals and errors
//
// A Result says what became of a report: Opened, Joined, Repeated, or Refused with the problem why, a strict.Problem
// that says what a report must be and never what it was. An error means intake couldn't finish, as when the case
// store fails or the context ends: the caller takes the report again later.
//
// # What the program does next
//
// Intake sends nothing and deletes nothing: a Result says what the program does next, in this order. First it
// acknowledges the report at once (SR6): it sends the reporter the Acknowledgement, a ticket update from the
// operator's key with the case's ticket number, when the operator promises to decide by, and the digest of the report
// as recorded (Report.RecordDigest), which the reporter's device checks against its own copy; then it moves the case
// to acknowledged. Last it runs Delete, which deletes the wrap the report came in, so the relay keeps no copy of it. A
// wrap refused with RateLimited isn't deleted: the program takes it again after RetryAfter.
//
// It reads and writes no file and no network, keeps no log, and reads the time from the clock it's given: the
// stores and the mailbox are seams the program fills.
//
// Level: molecule.
package intake
